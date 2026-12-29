Feature: History of tables with several rows per object

    Scenario: Only the row that changed moves into history
        Given the SQL statement history_parts
            """
            SELECT part, name,
                   to_char(valid_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_from,
                   to_char(valid_to AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_to
              FROM osm2pgsql_test_parts_history ORDER BY part
            """
        And the SQL statement live_parts
            """
            SELECT part, name,
                   to_char(valid_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_from
              FROM osm2pgsql_test_parts ORDER BY part
            """
        And the lua style
            """
            local parts = osm2pgsql.define_node_table('osm2pgsql_test_parts', {
                { column = 'part', type = 'text' },
                { column = 'name', type = 'text' },
            }, { history = true })

            function osm2pgsql.process_node(object)
                parts:insert({ part = 'a', name = object.tags.a })
                parts:insert({ part = 'b', name = object.tags.b })
            end
            """
        And the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Ta=1,b=1 x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful

        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Ta=1,b=2 x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And statement history_parts returns exactly
            | part | name | valid_from | valid_to   |
            | b    | 1    | 2024-01-01 | 2024-02-01 |
        And statement live_parts returns exactly
            | part | name | valid_from |
            | a    | 1    | 2024-01-01 |
            | b    | 2    | 2024-02-01 |

    Scenario: A no-op rewrite of a table with a json column leaves no history row
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'tags', type = 'json' },
            }, { history = true })

            function osm2pgsql.process_node(object)
                points:insert({ tags = object.tags })
            end
            """
        And the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful

        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=one x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And table osm2pgsql_test_points_history is empty
