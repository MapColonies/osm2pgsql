Feature: History filled on create in batches of way versions

    Earlier way versions are located in batches of up to 1000 ways or
    100,000 node refs. Batches that cut through the versions of a way, and
    batches cut by the node ref limit, must give the same tables as appends.

    1100 short ways with three versions each fill several batches by the way
    limit. 60 ways of 1000 nodes each then fill batches by the node ref
    limit. Nodes move together with an earlier way version (t2) and with the
    latest way version (t3).

    Background:
        Given the lua style
            """
            local lines = osm2pgsql.define_way_table('osm2pgsql_test_lines', {
                { column = 'name', type = 'text' },
                { column = 'geom', type = 'linestring', projection = 4326 },
            }, { history = true })

            function osm2pgsql.process_way(object)
                if object.tags.name then
                    lines:insert({ name = object.tags.name, geom = object:as_linestring() })
                end
            end
            """
        And the SQL statement keep_backfill
            """
            CREATE TABLE backfill_lines AS SELECT * FROM osm2pgsql_test_lines;
            CREATE TABLE backfill_lines_history AS SELECT * FROM osm2pgsql_test_lines_history
            """
        And the SQL statement differences
            """
            SELECT
              (SELECT count(*) FROM (
                 (SELECT way_id, name, ST_AsText(geom), valid_from FROM backfill_lines
                  EXCEPT ALL
                  SELECT way_id, name, ST_AsText(geom), valid_from FROM osm2pgsql_test_lines)
                 UNION ALL
                 (SELECT way_id, name, ST_AsText(geom), valid_from FROM osm2pgsql_test_lines
                  EXCEPT ALL
                  SELECT way_id, name, ST_AsText(geom), valid_from FROM backfill_lines)) d) AS lines,
              (SELECT count(*) FROM (
                 (SELECT way_id, name, ST_AsText(geom), valid_from, valid_to FROM backfill_lines_history
                  EXCEPT ALL
                  SELECT way_id, name, ST_AsText(geom), valid_from, valid_to FROM osm2pgsql_test_lines_history)
                 UNION ALL
                 (SELECT way_id, name, ST_AsText(geom), valid_from, valid_to FROM osm2pgsql_test_lines_history
                  EXCEPT ALL
                  SELECT way_id, name, ST_AsText(geom), valid_from, valid_to FROM backfill_lines_history)) d) AS lines_history
            """
        And the SQL statement row_counts
            """
            SELECT (SELECT count(*) FROM backfill_lines) AS lines,
                   (SELECT count(*) FROM backfill_lines_history) AS lines_history
            """

    Scenario Outline: A backfill over many batches equals appends (<middle>)
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x0 y0
            """
        And the OSM data format string
            """
            {chr(10).join(f'n{2*i+1} v1 dV t2024-01-01T00:00:00Z x{i/1000} y0' for i in range(1100))}
            {chr(10).join(f'n{2*i+1} v2 dV t2024-03-01T00:00:00Z x{i/1000} y-1' for i in range(0, 1100, 3))}
            {chr(10).join(f'n{2*i+2} v1 dV t2024-01-01T00:00:00Z x{i/1000} y1' for i in range(1100))}
            {chr(10).join(f'n{2*i+2} v2 dV t2024-02-01T00:00:00Z x{i/1000} y2' for i in range(1100))}
            {chr(10).join(f'n{10000+k} v1 dV t2024-01-01T00:00:00Z x{k/1000} y10' for k in range(1000))}
            {chr(10).join(f'n{10000+k} v2 dV t2024-02-01T00:00:00Z x{k/1000} y11' for k in range(0, 1000, 50))}
            {chr(10).join(f'n{10000+k} v2 dV t2024-03-01T00:00:00Z x{k/1000} y12' for k in range(25, 1000, 50))}
            {chr(10).join(f'w{1000+i} v1 dV t2024-01-01T00:00:00Z Tname=a{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{1000+i} v2 dV t2024-02-01T00:00:00Z Tname=a{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{1000+i} v3 dV t2024-03-01T00:00:00Z Tname=b{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{5000+j} v1 dV t2024-01-01T00:00:00Z Tname=r{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            {chr(10).join(f'w{5000+j} v2 dV t2024-02-01T00:00:00Z Tname=r{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            {chr(10).join(f'w{5000+j} v3 dV t2024-03-01T00:00:00Z Tname=s{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            """
        When running osm2pgsql flex with parameters
            | -c | -x | --history | <middle> |
        Then execution is successful
        When executing the SQL statement keep_backfill

        # The same versions, one state at a time.
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x0 y0
            """
        And the OSM data format string
            """
            {chr(10).join(f'n{2*i+1} v1 dV t2024-01-01T00:00:00Z x{i/1000} y0' for i in range(1100))}
            {chr(10).join(f'n{2*i+2} v1 dV t2024-01-01T00:00:00Z x{i/1000} y1' for i in range(1100))}
            {chr(10).join(f'n{10000+k} v1 dV t2024-01-01T00:00:00Z x{k/1000} y10' for k in range(1000))}
            {chr(10).join(f'w{1000+i} v1 dV t2024-01-01T00:00:00Z Tname=a{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{5000+j} v1 dV t2024-01-01T00:00:00Z Tname=r{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            """
        When running osm2pgsql flex with parameters
            | --slim | -c | -x | --history | -S | inline_style.lua |
        Then execution is successful

        Given the OSM data format string
            """
            {chr(10).join(f'n{2*i+2} v2 dV t2024-02-01T00:00:00Z x{i/1000} y2' for i in range(1100))}
            {chr(10).join(f'n{10000+k} v2 dV t2024-02-01T00:00:00Z x{k/1000} y11' for k in range(0, 1000, 50))}
            {chr(10).join(f'w{1000+i} v2 dV t2024-02-01T00:00:00Z Tname=a{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{5000+j} v2 dV t2024-02-01T00:00:00Z Tname=r{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful

        Given the OSM data format string
            """
            {chr(10).join(f'n{2*i+1} v2 dV t2024-03-01T00:00:00Z x{i/1000} y-1' for i in range(0, 1100, 3))}
            {chr(10).join(f'n{10000+k} v2 dV t2024-03-01T00:00:00Z x{k/1000} y12' for k in range(25, 1000, 50))}
            {chr(10).join(f'w{1000+i} v3 dV t2024-03-01T00:00:00Z Tname=b{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{5000+j} v3 dV t2024-03-01T00:00:00Z Tname=s{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            """
        When running osm2pgsql flex with parameters
            | --slim | -a |
        Then execution is successful

        Then statement row_counts returns exactly
            | lines | lines_history |
            | 1160  | 2320          |
        And statement differences returns exactly
            | lines | lines_history |
            | 0     | 0             |

        Examples:
            | middle |
            | --slim |
            |        |

    Scenario Outline: Node versions changed with ways are noted across batches (<middle>)
        # Every node moves with an earlier or the latest version of its way,
        # except n1, n201, ... n2001, which move once more on their own.
        Given the OSM history data
            """
            n1 v1 dV t2024-01-01T00:00:00Z x0 y0
            """
        And the OSM data format string
            """
            {chr(10).join(f'n{2*i+1} v1 dV t2024-01-01T00:00:00Z x{i/1000} y0' for i in range(1100))}
            {chr(10).join(f'n{2*i+1} v2 dV t2024-03-01T00:00:00Z x{i/1000} y-1' for i in range(0, 1100, 3))}
            {chr(10).join(f'n{2*i+1} v2 dV t2024-04-01T00:00:00Z x{i/1000} y-2' for i in range(1100) if i % 100 == 0 and i % 3 != 0)}
            {chr(10).join(f'n{2*i+1} v3 dV t2024-04-01T00:00:00Z x{i/1000} y-2' for i in range(1100) if i % 100 == 0 and i % 3 == 0)}
            {chr(10).join(f'n{2*i+2} v1 dV t2024-01-01T00:00:00Z x{i/1000} y1' for i in range(1100))}
            {chr(10).join(f'n{2*i+2} v2 dV t2024-02-01T00:00:00Z x{i/1000} y2' for i in range(1100))}
            {chr(10).join(f'n{10000+k} v1 dV t2024-01-01T00:00:00Z x{k/1000} y10' for k in range(1000))}
            {chr(10).join(f'n{10000+k} v2 dV t2024-02-01T00:00:00Z x{k/1000} y11' for k in range(0, 1000, 50))}
            {chr(10).join(f'n{10000+k} v2 dV t2024-03-01T00:00:00Z x{k/1000} y12' for k in range(25, 1000, 50))}
            {chr(10).join(f'w{1000+i} v1 dV t2024-01-01T00:00:00Z Tname=a{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{1000+i} v2 dV t2024-02-01T00:00:00Z Tname=a{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{1000+i} v3 dV t2024-03-01T00:00:00Z Tname=b{i} Nn{2*i+1},n{2*i+2}' for i in range(1100))}
            {chr(10).join(f'w{5000+j} v1 dV t2024-01-01T00:00:00Z Tname=r{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            {chr(10).join(f'w{5000+j} v2 dV t2024-02-01T00:00:00Z Tname=r{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            {chr(10).join(f'w{5000+j} v3 dV t2024-03-01T00:00:00Z Tname=s{j} N' + ','.join(f'n{10000+k}' for k in range(1000)) for j in range(60))}
            """
        When running osm2pgsql flex with parameters
            | -c | -x | --history | <middle> |
        Then execution is successful
        And the error output contains
            """
            11 node version(s) moved without a new version of a way using the node. History does not record these changes.
            """

        Examples:
            | middle |
            | --slim |
            |        |
