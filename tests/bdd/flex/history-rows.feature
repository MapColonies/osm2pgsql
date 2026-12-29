Feature: What history keeps of each change

    Background:
        Given the SQL statement history_versions
            """
            SELECT node_id, name,
                   to_char(valid_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_from,
                   to_char(valid_to AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_to
              FROM osm2pgsql_test_points_history
             ORDER BY node_id, valid_from
            """
        And the SQL statement live_versions
            """
            SELECT node_id, name,
                   to_char(valid_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_from
              FROM osm2pgsql_test_points
             ORDER BY node_id, name
            """
        And the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, { history = true })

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

    Scenario: A new feature leaves no history row
        Given the OSM data
            """
            n12 v1 dV t2024-02-01T00:00:00Z Tname=new x12.0 y12.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And table osm2pgsql_test_points_history is empty

    Scenario: The history row keeps the old version's valid_from
        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And statement history_versions returns exactly
            | node_id | name | valid_from | valid_to   |
            | 10      | one  | 2024-01-01 | 2024-02-01 |
        And statement live_versions returns exactly
            | node_id | name | valid_from |
            | 10      | two  | 2024-02-01 |

    Scenario: A new import after updates leaves the history empty
        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And table osm2pgsql_test_points_history has 1 row

        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, { history = true })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name, geom = object:as_point() })
            end
            """
        And the OSM history data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful
        And table osm2pgsql_test_points_history is empty

    Scenario: A column added to the live table by hand doesn't shift history values
        Given the SQL statement add_column
            """
            ALTER TABLE osm2pgsql_test_points ADD COLUMN extra int
            """
        When executing the SQL statement add_column
        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And statement history_versions returns exactly
            | node_id | name | valid_from | valid_to   |
            | 10      | one  | 2024-01-01 | 2024-02-01 |

    Scenario: History can't be turned on for a table on an update
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'point', projection = 4326 },
            }, { history = true })
            local more = osm2pgsql.define_node_table('osm2pgsql_test_more', {
                { column = 'name', type = 'text' },
            }, { history = true })

            function osm2pgsql.process_node(object)
                points:insert({ name = object.tags.name, geom = object:as_point() })
                more:insert({ name = object.tags.name })
            end
            """
        And the SQL statement create_more
            """
            CREATE TABLE osm2pgsql_test_more (node_id int8, name text, valid_from timestamptz)
            """
        When executing the SQL statement create_more
        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_more' has history enabled, but its history table 'osm2pgsql_test_more_history' does not exist.
            """

    Scenario: A generated create_only column is filled by the history table itself
        Given the lua style
            """
            local points = osm2pgsql.define_node_table('osm2pgsql_test_gen', {
                { column = 'name', type = 'text' },
                { column = 'len', sql_type = 'int GENERATED ALWAYS AS (length(name)) STORED', create_only = true },
            }, { history = true })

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
        Then execution is successful

        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=three x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And table osm2pgsql_test_gen_history contains exactly
            | node_id | name | len |
            | 10      | one  | 3   |
        And table osm2pgsql_test_gen contains exactly
            | node_id | name  | len |
            | 10      | three | 5   |
