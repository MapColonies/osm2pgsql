Feature: A create with history reads several versions of an object

    A history file holds every version of an object, sorted by type, id and
    version. A create with history (from --history or from 'history = true'
    in the Lua) needs one, and builds the live and middle tables from the
    latest version of each object.

    Background:
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, { history = true })

            local lines = osm2pgsql.define_way_table('osm2pgsql_test_lines', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'linestring', projection = 4326 },
            }, { history = true })

            function osm2pgsql.process_node(object)
                if object.tags.name then
                    points:insert({ name = object.tags.name, geom = object:as_point() })
                end
            end

            function osm2pgsql.process_way(object)
                lines:insert({ name = object.tags.name, geom = object:as_linestring() })
            end
            """
        And the SQL statement points
            """
            SELECT node_id, name, ST_AsText(geom) AS geom FROM osm2pgsql_test_points
            """
        And the SQL statement lines
            """
            SELECT way_id, name, ST_AsText(geom) AS geom FROM osm2pgsql_test_lines
            """

    Scenario: The live tables hold the latest version of each object
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x1.0 y1.0
            n1 v2 dV t2024-02-01T00:00:00Z x1.5 y1.0
            n2 v1 dV t2024-01-01T00:00:00Z x2.0 y2.0
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            n10 v3 dV t2024-03-01T00:00:00Z Tname=three x11.0 y10.0
            w20 v1 dV t2024-01-01T00:00:00Z Tname=road Nn1,n2
            w20 v2 dV t2024-02-01T00:00:00Z Tname=street Nn1,n2
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution is successful
        And statement points returns exactly
            | node_id | name  | geom          |
            | 10      | three | POINT(11 10)  |
        And statement lines returns exactly
            | way_id | name   | geom                  |
            | 20     | street | LINESTRING(1.5 1,2 2) |

    Scenario: An object whose latest version is deleted has no live row
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x1.0 y1.0
            n2 v1 dV t2024-01-01T00:00:00Z x2.0 y2.0
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n10 v2 dD t2024-02-01T00:00:00Z x10.0 y10.0
            n11 v1 dV t2024-01-01T00:00:00Z Tname=kept x11.0 y11.0
            w20 v1 dV t2024-01-01T00:00:00Z Tname=road Nn1,n2
            w20 v2 dD t2024-02-01T00:00:00Z
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution is successful
        And statement points returns exactly
            | node_id | name | geom         |
            | 11      | kept | POINT(11 11) |
        And table osm2pgsql_test_lines has 0 rows

    Scenario: The middle tables hold one version per id
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x1.0 y1.0
            n1 v2 dV t2024-02-01T00:00:00Z x1.5 y1.0
            n2 v1 dV t2024-01-01T00:00:00Z x2.0 y2.0
            n3 v1 dV t2024-01-01T00:00:00Z x3.0 y3.0
            n3 v2 dD t2024-02-01T00:00:00Z x3.0 y3.0
            w20 v1 dV t2024-01-01T00:00:00Z Tname=road Nn1,n2
            w20 v2 dV t2024-02-01T00:00:00Z Tname=street Nn1,n2
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution is successful
        And table planet_osm_nodes contains exactly
            | id | version |
            | 1  | 2       |
            | 2  | 1       |
        And table planet_osm_ways contains exactly
            | id | version |
            | 20 | 2       |

    Scenario: The log says history is filled from input with several versions
        Given the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution is successful
        And the error output contains
            """
            Input holds several versions of objects: filling history from it.
            """

    Scenario: The log says history starts empty from a history file with one version per object
        Given the OSM history data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            n11 v1 dV t2024-01-01T00:00:00Z Tname=one x11.0 y11.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution is successful
        And the error output contains
            """
            History file holds one version per object: history starts empty.
            """

    Scenario: Several versions of an object without history are rejected
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name })
            end
            """
        And the OSM data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Input data is not ordered: node id 10 appears more than once.
            """

    Scenario: Several versions of an object in append mode are rejected
        Given the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution is successful

        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            n10 v3 dV t2024-03-01T00:00:00Z Tname=three x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution fails
        And the error output contains
            """
            Input data is not ordered: node id 10 appears more than once.
            """

    Scenario: Versions of an object out of order are rejected
        Given the input file 'history-versions-out-of-order.osh.opl'
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution fails
        And the error output contains
            """
            Input data is not ordered: node id 10 version 1 after version 2.
            """

    Scenario: A change file is rejected on create with --history
        Given the input file 'history-change.osc'
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution fails
        And the error output contains
            """
            Reading an OSM change file only works in append mode.
            """

    Scenario: History in the Lua alone fills history from a history file
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x1.0 y1.0
            n2 v1 dV t2024-01-01T00:00:00Z x2.0 y2.0
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            w20 v1 dV t2024-01-01T00:00:00Z Tname=road Nn1,n2
            w20 v2 dV t2024-03-01T00:00:00Z Tname=street Nn1,n2
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful
        And table osm2pgsql_test_points_history contains exactly
            | node_id | name |
            | 10      | one  |
        And statement points returns exactly
            | node_id | name | geom         |
            | 10      | two  | POINT(10 10) |
        And table osm2pgsql_test_lines_history contains exactly
            | way_id | name |
            | 20     | road |
        And statement lines returns exactly
            | way_id | name   | geom                |
            | 20     | street | LINESTRING(1 1,2 2) |

    Scenario: A create with history in the Lua fails on a file that isn't a history file
        Given the OSM data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' has history, so a new import needs a history file (PBF with the HistoricalInformation header, or an .osh file). '-' is not one.
            """
        And there are no tables osm2pgsql_test_points, osm2pgsql_test_points_history
        And there are no tables osm2pgsql_test_lines, osm2pgsql_test_lines_history
        And table planet_osm_nodes is empty
        And table planet_osm_ways is empty
        And table planet_osm_rels is empty

    Scenario: A create with --history fails on a file that isn't a history file
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name })
            end
            """
        And the OSM data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' has history, so a new import needs a history file (PBF with the HistoricalInformation header, or an .osh file). '-' is not one.
            """
        And there are no tables osm2pgsql_test_points, osm2pgsql_test_points_history
        And table planet_osm_nodes is empty
        And table planet_osm_ways is empty
        And table planet_osm_rels is empty

    Scenario: A history file is rejected by a create without history
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name })
            end
            """
        And the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Reading an OSM change file only works in append mode.
            """

    Scenario: A PBF with the HistoricalInformation header is a history file
        Given the OSM data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        And the OSM data as a PBF file with the HistoricalInformation header
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful
        And table osm2pgsql_test_points_history contains exactly
            | node_id | name |
            | 10      | one  |
        And statement points returns exactly
            | node_id | name | geom         |
            | 10      | two  | POINT(10 10) |

    Scenario: A PBF without the HistoricalInformation header is not a history file
        Given the OSM data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        And the OSM data as a PBF file
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' has history, so a new import needs a history file
            """
        And the error output contains
            """
            data.pbf' is not one.
            """
        And there are no tables osm2pgsql_test_points, osm2pgsql_test_points_history
        And table planet_osm_nodes is empty

    Scenario: A history file with a relation fails
        Given the lua style
            """
            local lines = osm2pgsql.define_way_table('osm2pgsql_test_lines', {
                { column = 'name', type = 'text' },
            }, { history = true })

            function osm2pgsql.process_way(object)
                lines:insert({ name = object.tags.name })
            end
            """
        And the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x10.0 y10.0
            n2 v1 dV t2024-01-01T00:00:00Z x10.1 y10.0
            w20 v1 dV t2024-01-01T00:00:00Z Tname=road Nn1,n2
            r30 v1 dV t2024-01-01T00:00:00Z Ttype=route,name=bus Mw20@
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            The history file holds relation 30. History can't be filled from relations: a history file must hold only nodes and ways.
            """

