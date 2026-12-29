/**
 * SPDX-License-Identifier: GPL-2.0-or-later
 *
 * This file is part of osm2pgsql (https://osm2pgsql.org/).
 *
 * Copyright (C) 2006-2026 by the osm2pgsql developer community.
 * For a full list of authors see the git log.
 */

#include <memory>
#include <queue>
#include <stdexcept>
#include <vector>

#include <osmium/io/any_input.hpp>
#include <osmium/visitor.hpp>

#include "format.hpp"
#include "input.hpp"
#include "logging.hpp"
#include "osmdata.hpp"
#include "progress-display.hpp"

type_id check_input(type_id const &last, type_id curr,
                    bool multiple_versions)
{
    if (curr.id < 0) {
        throw fmt_error("Negative OSM object ids are not allowed: {} id {}.",
                        osmium::item_type_to_name(curr.type), curr.id);
    }

    if (last.type == curr.type) {
        if (last.id < curr.id) {
            return curr;
        }

        if (last.id > curr.id) {
            throw fmt_error("Input data is not ordered: {} id {} after {}.",
                            osmium::item_type_to_name(last.type), curr.id,
                            last.id);
        }

        if (!multiple_versions) {
            throw fmt_error("Input data is not ordered:"
                            " {} id {} appears more than once.",
                            osmium::item_type_to_name(last.type), curr.id);
        }

        if (last.version < curr.version) {
            return curr;
        }

        throw fmt_error("Input data is not ordered:"
                        " {} id {} version {} after version {}.",
                        osmium::item_type_to_name(last.type), curr.id,
                        curr.version, last.version);
    }

    if (item_type_to_nwr_index(last.type) <=
        item_type_to_nwr_index(curr.type)) {
        return curr;
    }

    throw fmt_error("Input data is not ordered: {} after {}.",
                    osmium::item_type_to_name(curr.type),
                    osmium::item_type_to_name(last.type));
}

type_id check_input(type_id const &last, osmium::OSMObject const &object,
                    bool multiple_versions)
{
    return check_input(last, {object.type(), object.id(), object.version()},
                       multiple_versions);
}

namespace {

/**
 * A data source is where we get the OSM objects from, one at a time. It
 * wraps the osmium::io::Reader.
 */
class data_source_t
{
public:
    data_source_t(osmium::io::File const &file, bool multiple_versions)
    : m_reader(std::make_unique<osmium::io::Reader>(file)),
      m_multiple_versions(multiple_versions)
    {
        get_next_nonempty_buffer();
        m_last = check_input(m_last, *m_it, m_multiple_versions);
    }

    bool empty() const noexcept { return !m_buffer; }

    bool next()
    {
        assert(!empty());
        ++m_it;

        while (m_it == m_end) {
            if (!get_next_nonempty_buffer()) {
                return false;
            }
        }

        m_last = check_input(m_last, *m_it, m_multiple_versions);
        return true;
    }

    osmium::OSMObject *get() noexcept
    {
        assert(!empty());
        return &*m_it;
    }

    std::size_t offset() const noexcept { return m_reader->offset(); }

    void close()
    {
        m_reader->close();
        m_reader.reset();
    }

private:
    bool get_next_nonempty_buffer()
    {
        while ((m_buffer = m_reader->read())) {
            m_it = m_buffer.begin<osmium::OSMObject>();
            m_end = m_buffer.end<osmium::OSMObject>();
            if (m_it != m_end) {
                return true;
            }
        }
        return false;
    }

    using iterator = osmium::memory::Buffer::t_iterator<osmium::OSMObject>;

    std::unique_ptr<osmium::io::Reader> m_reader;
    osmium::memory::Buffer m_buffer;
    iterator m_it;
    iterator m_end;
    type_id m_last = {osmium::item_type::node, 0};
    bool m_multiple_versions;

}; // class data_source_t

/**
 * A element in a priority queue of OSM objects. Holds a pointer to the OSM
 * object as well as a pointer to the source the OSM object came from.
 */
class queue_element_t
{
public:
    queue_element_t(osmium::OSMObject *object, data_source_t *source) noexcept
    : m_object(object), m_source(source)
    {}

    osmium::OSMObject const &object() const noexcept { return *m_object; }

    osmium::OSMObject &object() noexcept { return *m_object; }

    data_source_t *data_source() const noexcept { return m_source; }

    friend bool operator<(queue_element_t const &lhs,
                          queue_element_t const &rhs) noexcept
    {
        // This is needed for the priority queue. We want objects with smaller
        // id (and earlier versions of the same object) to come first, but
        // the priority queue expects largest first. So we need to reverse the
        // comparison here.
        return lhs.object() > rhs.object();
    }

    friend bool operator==(queue_element_t const &lhs,
                           queue_element_t const &rhs) noexcept
    {
        return lhs.object().type() == rhs.object().type() &&
               lhs.object().id() == rhs.object().id();
    }

    friend bool operator!=(queue_element_t const &lhs,
                           queue_element_t const &rhs) noexcept
    {
        return !(lhs == rhs);
    }

    bool same_version(queue_element_t const &other) const noexcept
    {
        return *this == other &&
               object().version() == other.object().version();
    }

private:
    osmium::OSMObject *m_object;
    data_source_t *m_source;

}; // class queue_element_t

class input_context_t
{
public:
    input_context_t(osmdata_t *osmdata, progress_display_t *progress,
                    bool append, bool multiple_versions)
    : m_osmdata(osmdata), m_progress(progress), m_append(append),
      m_multiple_versions(multiple_versions)
    {
        assert(osmdata);
        assert(progress);
    }

    /**
     * Process an object. With multiple versions it is held back until the
     * next object shows whether a later version of it follows.
     */
    void apply(osmium::OSMObject *object)
    {
        if (!m_multiple_versions) {
            process(object);
            return;
        }

        // History of relations would need member ways located at each
        // relation version's time, which the backfill doesn't do. Our
        // change source emits no relations, so one here is unexpected.
        if (object->type() == osmium::item_type::relation) {
            throw fmt_error("The history file holds relation {}. History"
                            " can't be filled from relations: a history"
                            " file must hold only nodes and ways.",
                            object->id());
        }

        if (has_latest()) {
            auto &latest = latest_version();
            if (latest.type() == object->type() &&
                latest.id() == object->id()) {
                m_saw_versions = true;
                if (latest.visible()) {
                    m_osmdata->earlier_version(latest, object->timestamp());
                }
            } else {
                process_latest_version();
            }
            m_latest.clear();
        }

        // Earlier versions of ways need all nodes, so the switch to the next
        // type happens when its first object is read, not processed.
        start_type(object->type());

        m_latest.add_item(*object);
        m_latest.commit();
    }

    void eof()
    {
        if (m_multiple_versions) {
            if (has_latest()) {
                process_latest_version();
            }
            if (m_saw_versions) {
                log_info("Input holds several versions of objects:"
                         " filling history from it.");
            } else {
                log_info("History file holds one version per object:"
                         " history starts empty.");
            }
        }

        switch (m_last_type) {
        case osmium::item_type::node:
            m_osmdata->after_nodes();
            // fallthrough
        case osmium::item_type::way:
            m_osmdata->after_ways();
            break;
        default:
            break;
        }

        m_osmdata->after_relations();
        m_progress->print_summary();
    }

private:
    bool has_latest() const noexcept { return m_latest.committed() != 0; }

    osmium::OSMObject &latest_version()
    {
        return *m_latest.begin<osmium::OSMObject>();
    }

    void process_latest_version()
    {
        auto &latest = latest_version();
        if (latest.visible()) {
            process(&latest);
        }
    }

    void process(osmium::OSMObject *object)
    {
        if (!m_append && object->deleted()) {
            throw std::runtime_error{"Input file contains deleted objects but "
                                     "you are not in append mode."};
        }

        start_type(object->type());

        osmium::apply_item(*object, *m_osmdata, *m_progress);
    }

    void start_type(osmium::item_type type)
    {
        if (m_last_type == type) {
            return;
        }

        if (m_last_type == osmium::item_type::node) {
            m_osmdata->after_nodes();
            m_progress->start_way_counter();
        }
        if (type == osmium::item_type::relation) {
            m_osmdata->after_ways();
            m_progress->start_relation_counter();
        }
        m_last_type = type;
    }

    osmdata_t *m_osmdata;
    progress_display_t *m_progress;
    osmium::item_type m_last_type = osmium::item_type::node;
    bool m_append;
    bool m_multiple_versions;

    /// The latest version seen so far of the current object.
    osmium::memory::Buffer m_latest{
        1024, osmium::memory::Buffer::auto_grow::yes};

    bool m_saw_versions = false;
}; // class input_context_t

file_info process_single_file(osmium::io::File const &file, osmdata_t *osmdata,
                              progress_display_t *progress, bool append,
                              bool multiple_versions)
{
    file_info finfo;

    osmium::io::Reader reader{file};
    finfo.header = reader.header();
    type_id last{osmium::item_type::node, 0};

    input_context_t ctx{osmdata, progress, append, multiple_versions};
    while (osmium::memory::Buffer buffer = reader.read()) {
        for (auto &object : buffer.select<osmium::OSMObject>()) {
            last = check_input(last, object, multiple_versions);
            ctx.apply(&object);
            if (object.timestamp() > finfo.last_timestamp) {
                finfo.last_timestamp = object.timestamp();
            }
        }
    }
    ctx.eof();

    reader.close();

    return finfo;
}

file_info process_multiple_files(std::vector<osmium::io::File> const &files,
                                 osmdata_t *osmdata,
                                 progress_display_t *progress, bool append,
                                 bool multiple_versions)
{
    file_info finfo;

    std::vector<data_source_t> data_sources;
    data_sources.reserve(files.size());

    std::priority_queue<queue_element_t> queue;

    for (osmium::io::File const &file : files) {
        data_sources.emplace_back(file, multiple_versions);

        if (!data_sources.back().empty()) {
            queue.emplace(data_sources.back().get(), &data_sources.back());
        }
    }

    input_context_t ctx{osmdata, progress, append, multiple_versions};
    while (!queue.empty()) {
        auto element = queue.top();
        queue.pop();
        // The same object in several files is processed once. With multiple
        // versions that applies to each version.
        bool const repeated =
            !queue.empty() && (multiple_versions
                                   ? element.same_version(queue.top())
                                   : element == queue.top());
        if (!repeated) {
            ctx.apply(&element.object());
            if (element.object().timestamp() > finfo.last_timestamp) {
                finfo.last_timestamp = element.object().timestamp();
            }
        }

        auto *source = element.data_source();
        if (source->next()) {
            queue.emplace(source->get(), source);
        }
    }
    ctx.eof();

    for (auto &data_source : data_sources) {
        data_source.close();
    }

    return finfo;
}

/**
 * A history file is named or typed as one (.osh, -r osh.opl), or is a PBF
 * whose header has the HistoricalInformation feature. Only PBF headers are
 * read: in XML and o5m the header flag marks change files, not history.
 */
bool is_history_file(osmium::io::File const &file)
{
    if (file.has_multiple_object_versions()) {
        return true;
    }

    // Stdin can't be read twice.
    if (file.format() != osmium::io::file_format::pbf ||
        file.filename().empty()) {
        return false;
    }

    osmium::io::Reader reader{file, osmium::osm_entity_bits::nothing};
    bool const history = reader.header().has_multiple_object_versions();
    reader.close();
    return history;
}

} // anonymous namespace

std::vector<osmium::io::File>
prepare_input_files(std::vector<std::string> const &input_files,
                    std::string const &input_format, bool append)
{
    std::vector<osmium::io::File> files;

    for (auto const &filename : input_files) {
        osmium::io::File const file{filename, input_format};

        if (file.format() == osmium::io::file_format::unknown) {
            if (input_format.empty()) {
                throw fmt_error("Cannot detect file format for '{}'."
                                " Try using -r.",
                                filename);
            }
            throw fmt_error("Unknown file format '{}'.", input_format);
        }

        // History files are checked in check_create_input(), once the
        // config has said which tables keep history.
        bool const change_file = file.is_true("xml_change_format") ||
                                 file.is_true("o5c_change_format");
        if (!append && change_file) {
            throw std::runtime_error{
                "Reading an OSM change file only works in append mode."};
        }

        log_debug("Reading file: {}", filename);

        files.emplace_back(file);
    }

    return files;
}

void check_create_input(std::vector<osmium::io::File> const &files,
                        std::string const &history_table)
{
    for (auto const &file : files) {
        if (history_table.empty()) {
            if (file.has_multiple_object_versions()) {
                throw std::runtime_error{
                    "Reading an OSM change file only works in append mode."};
            }
            continue;
        }

        if (!is_history_file(file)) {
            throw fmt_error(
                "Table '{}' has history, so a new import needs a history file"
                " (PBF with the HistoricalInformation header, or an .osh"
                " file). '{}' is not one.",
                history_table, file.filename().empty() ? "-" : file.filename());
        }
    }
}

file_info process_files(std::vector<osmium::io::File> const &files,
                        osmdata_t *osmdata, bool append,
                        bool multiple_versions, bool show_progress)
{
    assert(osmdata);

    progress_display_t progress{show_progress};

    if (files.size() == 1) {
        return process_single_file(files.front(), osmdata, &progress, append,
                                   multiple_versions);
    }

    return process_multiple_files(files, osmdata, &progress, append,
                                  multiple_versions);
}
