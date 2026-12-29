Feature: History tables keep superseded versions

    Background:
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
        And the SQL statement history_rows
            """
            SELECT node_id, name FROM osm2pgsql_test_points_history
            """
        And the SQL statement timeline_contiguous
            """
            SELECT bool_and(h.valid_to = b.valid_from) AS contiguous
              FROM osm2pgsql_test_points_history h
              JOIN osm2pgsql_test_points b USING (node_id)
            """
        And the OSM history data
            """
            n10 v1 dV t2024-01-01T00:00:00Z Tname=one x10.0 y10.0
            n11 v1 dV t2024-01-01T00:00:00Z Tname=other x11.0 y11.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x |
        Then execution is successful

    Scenario: A changed row moves into history and the timeline has no gap
        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And statement history_rows returns exactly
            | node_id | name |
            | 10      | one  |
        And statement timeline_contiguous returns exactly
            | contiguous |
            | True       |

    Scenario: An unchanged rewrite leaves no history row and no gap
        Given the OSM data
            """
            n10 v2 dV t2024-02-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful

        Given the OSM data
            """
            n10 v3 dV t2024-03-01T00:00:00Z Tname=two x10.0 y10.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And statement history_rows returns exactly
            | node_id | name |
            | 10      | one  |
        And statement timeline_contiguous returns exactly
            | contiguous |
            | True       |

    Scenario: A deleted row moves into history
        Given the OSM data
            """
            n11 v2 dD t2024-02-01T00:00:00Z x11.0 y11.0
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful
        And statement history_rows returns exactly
            | node_id | name  |
            | 11      | other |
        And table osm2pgsql_test_points_history contains exactly
            | node_id | valid_to IS NOT NULL AND valid_to > valid_from |
            | 11      | True                                           |
        And table osm2pgsql_test_points contains exactly
            | node_id |
            | 10      |
