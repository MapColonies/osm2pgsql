Feature: History of tables with typed ids

    Tables with 'any' ids delete by type and id, a separate path from node
    tables.

    Scenario: A changed way and a deleted relation move into history
        Given the lua style
            """
            local things = osm2pgsql.define_table({
                name = 'osm2pgsql_test_things',
                ids = { type = 'any', id_column = 'osm_id', type_column = 'osm_type' },
                columns = { { column = 'name', type = 'text' } },
                history = true,
            })

            function osm2pgsql.process_way(object)
                things:insert({ name = object.tags.name })
            end

            function osm2pgsql.process_relation(object)
                things:insert({ name = object.tags.name })
            end
            """
        And the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x10.0 y10.0
            n2 v1 dV t2024-01-01T00:00:00Z x10.1 y10.0
            w20 v1 dV t2024-01-01T00:00:00Z Tname=road Nn1,n2
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful

        Given the OSM data
            """
            r30 v1 dV t2024-01-01T00:00:00Z Ttype=route,name=bus Mw20@
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful

        Given the OSM data
            """
            w20 v2 dV t2024-02-01T00:00:00Z Tname=street Nn1,n2
            r30 v2 dD t2024-02-01T00:00:00Z
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And table osm2pgsql_test_things_history contains exactly
            | osm_type | osm_id | name | to_char(valid_to AT TIME ZONE 'UTC', 'YYYY-MM-DD') |
            | W        | 20     | road | 2024-02-01                                         |
            | R        | 30     | bus  | 2024-02-01                                         |
        And table osm2pgsql_test_things contains exactly
            | osm_type | osm_id | name   |
            | W        | 20     | street |
