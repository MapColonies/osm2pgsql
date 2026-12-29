#ifndef OSM2PGSQL_OSMDATA_HPP
#define OSM2PGSQL_OSMDATA_HPP

/**
 * SPDX-License-Identifier: GPL-2.0-or-later
 *
 * This file is part of osm2pgsql (https://osm2pgsql.org/).
 *
 * Copyright (C) 2006-2026 by the osm2pgsql developer community.
 * For a full list of authors see the git log.
 */

/**
 * \file
 *
 * It contains the osmdata_t class.
 */

#include <cstddef>
#include <memory>
#include <string>
#include <vector>

#include <osmium/fwd.hpp>
#include <osmium/handler.hpp>
#include <osmium/memory/buffer.hpp>
#include <osmium/osm/box.hpp>
#include <osmium/osm/timestamp.hpp>

#include "idlist.hpp"
#include "osmtypes.hpp"
#include "pgsql-params.hpp"

class middle_t;
class node_history_t;
class output_t;
struct options_t;

/**
 * This class guides the processing of the OSM data through its multiple
 * stages. It calls upon the the middle and the output to do their work.
 *
 * It also does the dependency management, keeping track of the dependencies
 * between OSM objects (nodes in ways and members of relations).
 */
class osmdata_t : public osmium::handler::Handler
{
public:
    /// history_input: a create reads a history file into history tables.
    osmdata_t(std::shared_ptr<middle_t> mid, std::shared_ptr<output_t> output,
              options_t const &options, bool history_input = false);

    osmdata_t(osmdata_t const &) = delete;
    osmdata_t &operator=(osmdata_t const &) = delete;

    osmdata_t(osmdata_t &&) = delete;
    osmdata_t &operator=(osmdata_t &&) = delete;

    ~osmdata_t();

    void node(osmium::Node const &node);
    void way(osmium::Way &way);
    void relation(osmium::Relation const &rel);

    /**
     * Process an earlier version of a node or way on a create from a history
     * file. It was valid until valid_to, the timestamp of the next version.
     * A way gets the locations its nodes had at its own timestamp. Ways are
     * held back and located in batches, see hold_way().
     */
    void earlier_version(osmium::OSMObject &object, osmium::Timestamp valid_to);

    void after_nodes();
    void after_ways();
    void after_relations();

    /**
     * Rest of the processing (stages 1b, 1c, 2, and database postprocessing).
     * This is called once after the input files are processed.
     */
    void stop();

    // These getters are needed only for tests
    idlist_t const &get_pending_way_ids() const noexcept
    {
        return m_ways_pending_tracker;
    }

    idlist_t const &get_pending_relation_ids() const noexcept
    {
        return m_rels_pending_tracker;
    }

private:
    /**
     * Run stage 1b and stage 1c processing: Process dependent objects in
     * append mode.
     */
    void process_dependents();

    /// Add the latest version of a way to the middle and the output.
    void add_way(osmium::Way &way);

    /**
     * On a create from a history file, every way version, earlier or latest,
     * is held back here, so that the node locations of many earlier versions
     * are fetched with one query. The ways are processed in their input
     * order when the batch is full and when the ways end.
     */
    void hold_way(osmium::Way const &way, bool earlier,
                  osmium::Timestamp valid_to);

    /// Locate and process the ways held back by hold_way().
    void flush_held_ways();

    /**
     * In append mode all new and changed nodes will be added to this. After
     * all nodes are read this is used to figure out which parent ways and
     * relations reference these nodes. Deleted nodes are not stored in here,
     * because all ways and relations that referenced deleted nodes must be in
     * the change file, too, and so we don't have to find out which ones they
     * are.
     */
    idlist_t m_changed_nodes;

    /**
     * In append mode all new and changed ways will be added to this. After
     * all ways are read this is used to figure out which parent relations
     * reference these ways. Deleted ways are not stored in here, because all
     * relations that referenced deleted ways must be in the change file, too,
     * and so we don't have to find out which ones they are.
     */
    idlist_t m_changed_ways;

    /**
     * In append mode all new and changed relations will be added to this.
     * This is then used to remove already processed relations from the
     * pending list.
     */
    idlist_t m_changed_relations;

    idlist_t m_ways_pending_tracker;
    idlist_t m_rels_pending_tracker;

    std::shared_ptr<middle_t> m_mid;
    std::shared_ptr<output_t> m_output;

    /// Every node version, on a create with --history (else nullptr).
    std::unique_ptr<node_history_t> m_node_history;

    /// A way held back by hold_way(), in the same order as in the buffer.
    struct held_way_t
    {
        osmium::Timestamp valid_to;
        bool earlier;
    };

    /// Copies of the held ways: the input buffer they came from is reused.
    osmium::memory::Buffer m_held_ways_buffer{
        1024UL * 1024UL, osmium::memory::Buffer::auto_grow::yes};
    std::vector<held_way_t> m_held_ways;
    std::size_t m_held_node_refs = 0;

    connection_params_t m_connection_params;

    // Bounding box for node import (or invalid Box if everything should be
    // imported).
    osmium::Box m_bbox;

    unsigned int m_num_procs;
    bool m_append;
    bool m_droptemp;
};

#endif // OSM2PGSQL_OSMDATA_HPP
