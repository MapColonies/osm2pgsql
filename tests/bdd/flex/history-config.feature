Feature: Errors in the history settings of a Lua config

    Background:
        Given the OSM data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            """

    Scenario: history must be a boolean
        Given the lua style
            """
            osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            }, { history = 'yes' })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            The 'history' field in table 'osm2pgsql_test_points' must be a boolean.
            """

    Scenario: history needs ids
        Given the lua style
            """
            osm2pgsql.define_table({
                name = 'osm2pgsql_test_points',
                columns = { { column = 'name', type = 'text' } },
                history = true,
            })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' has history enabled but no ids.
            """

    Scenario Outline: The history columns can not be defined in the Lua
        Given the lua style
            """
            osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
                { column = '<column>', type = 'text' },
            }, { history = true })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' has history enabled, so column '<column>' is added by osm2pgsql and must not be defined in the Lua config.
            """

        Examples:
            | column     |
            | valid_from |
            | valid_to   |
            | validity   |

    Scenario: history_partition needs history
        Given the lua style
            """
            osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            }, { history_partition = { column = 'name', by = 'hash', count = 4 } })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points' sets 'history_partition' but has no history.
            """

    Scenario: A hash partition count out of range is refused
        Given the lua style
            """
            osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            }, { partition = { column = 'name', by = 'hash', count = 1e10 } })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Hash partitioning in table 'osm2pgsql_test_points' needs 'count' set to an integer from 2 to 1024.
            """

    Scenario: A table named like another table's history table is refused
        Given the lua style
            """
            osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            }, { history = true })
            osm2pgsql.define_node_table('osm2pgsql_test_points_history', {
                { column = 'name', type = 'text' },
            })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            Table 'osm2pgsql_test_points_history' has the name of the history table of table 'osm2pgsql_test_points'.
            """

    Scenario: A history table named like an earlier table is refused
        Given the lua style
            """
            osm2pgsql.define_node_table('osm2pgsql_test_points_history', {
                { column = 'name', type = 'text' },
            })
            osm2pgsql.define_node_table('osm2pgsql_test_points', {
                { column = 'name', type = 'text' },
            }, { history = true })
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution fails
        And the error output contains
            """
            The history table of table 'osm2pgsql_test_points' would be named 'osm2pgsql_test_points_history', like another table in the config.
            """
