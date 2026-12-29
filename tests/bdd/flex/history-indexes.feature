Feature: Indexes on history tables defined in Lua

    Background:
        Given the SQL statement history_indexes
            """
            SELECT indexdef FROM pg_indexes
             WHERE schemaname = 'public'
               AND tablename = 'osm2pgsql_test_points_history'
            """
        And the SQL statement live_indexes
            """
            SELECT indexdef FROM pg_indexes
             WHERE schemaname = 'public'
               AND tablename = 'osm2pgsql_test_points'
            """
        And the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """

    Scenario: history_indexes are built on the history table only
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, {
                history = true,
                history_indexes = {
                    { column = 'name', method = 'btree' },
                    { column = { 'name', 'valid_to' }, method = 'btree' },
                },
            })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name, geom = object:as_point() })
            end
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful
        And statement history_indexes returns
            | indexdef!substr |
            | USING btree (name) |
            | USING btree (name, valid_to) |
            | USING gist (geom, validity) |
        And statement live_indexes returns exactly
            | indexdef!substr |
            | USING gist (geom) |
            | USING btree (node_id) |

    Scenario: history_indexes are built again by every create
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, {
                history = true,
                history_indexes = { { column = 'name', method = 'btree' } },
            })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name, geom = object:as_point() })
            end
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, {
                history = true,
                history_indexes = { { column = 'name', method = 'btree' } },
            })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name, geom = object:as_point() })
            end
            """
        And the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful
        And statement history_indexes returns
            | indexdef!substr |
            | USING btree (name) |

    Scenario: history_indexes need history
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, {
                history_indexes = { { column = 'name', method = 'btree' } },
            })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' sets 'history_indexes' but has no history.
            """

    Scenario: A unique history index is refused
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, {
                history = true,
                history_indexes = { { column = 'name', method = 'btree', unique = true } },
            })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Index on the history of table 'osm2pgsql_test_points' can not be unique
            """

    Scenario: An unknown history index column is refused
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, {
                history = true,
                history_indexes = { { column = 'nope', method = 'btree' } },
            })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Unknown column 'nope' in table 'osm2pgsql_test_points'.
            """
