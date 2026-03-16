CREATE OR REPLACE PROCEDURE `bachelorarbeit-477819.benchmark.run_tpch`(dataset_name STRING)
BEGIN
  DECLARE project_id  STRING DEFAULT 'bachelorarbeit-477819';
  DECLARE SRC         STRING DEFAULT FORMAT('%s.%s', project_id, dataset_name);
  DECLARE start_time  TIMESTAMP;
  DECLARE end_time    TIMESTAMP;
  DECLARE duration_ms INT64;
  DECLARE sql_text    STRING;

  -- TPC-H Query-Liste (Platzhalter: ${SRC})
  CREATE TEMP TABLE queries AS
  SELECT * FROM UNNEST([
    -- Q1
    STRUCT(
      1 AS q,
      """
      SELECT
        l_returnflag, l_linestatus,
        SUM(l_quantity)                               AS sum_qty,
        SUM(l_extendedprice)                          AS sum_base_price,
        SUM(l_extendedprice * (1 - l_discount))       AS sum_disc_price,
        SUM(l_extendedprice * (1 - l_discount) * (1 + l_tax)) AS sum_charge,
        AVG(l_quantity)                               AS avg_qty,
        AVG(l_extendedprice)                          AS avg_price,
        AVG(l_discount)                               AS avg_disc,
        COUNT(*)                                      AS count_order
      FROM `${SRC}.lineitem`
      WHERE l_shipdate <= DATE '1998-12-01' - INTERVAL 90 DAY
      GROUP BY l_returnflag, l_linestatus
      ORDER BY l_returnflag, l_linestatus
      """ AS sql
    ),

    -- Q2
    STRUCT(
      2 AS q,
      """
      SELECT
        s_acctbal, s_name, n_name, p_partkey, p_mfgr,
        s_address, s_phone, s_comment
      FROM `${SRC}.part` p
      JOIN `${SRC}.partsupp` ps ON p.p_partkey = ps.ps_partkey
      JOIN `${SRC}.supplier` s ON ps.ps_suppkey = s.s_suppkey
      JOIN `${SRC}.nation` n ON s.s_nationkey = n.n_nationkey
      WHERE p_size = 15
        AND p_type LIKE '%BRASS'
        AND ps_supplycost = (
          SELECT MIN(ps_supplycost)
          FROM `${SRC}.partsupp` ps2
          WHERE ps2.ps_partkey = p.p_partkey
        )
      ORDER BY s_acctbal DESC, n_name, s_name, p_partkey
      LIMIT 100
      """ AS sql
    ),
STRUCT(3 AS q, r"""
SELECT
  l.l_orderkey,
  SUM(l.l_extendedprice * (1 - l.l_discount)) AS revenue,
  o.o_orderdate,
  o.o_shippriority
FROM `${SRC}.customer` c
JOIN `${SRC}.orders` o
  ON c.c_custkey = o.o_custkey
JOIN `${SRC}.lineitem` l
  ON l.l_orderkey = o.o_orderkey
WHERE
  c.c_mktsegment = 'BUILDING'
  AND o.o_orderdate < DATE '1995-03-15'
  AND l.l_shipdate > DATE '1995-03-15'
GROUP BY
  l.l_orderkey, o.o_orderdate, o.o_shippriority
ORDER BY
  revenue DESC, o.o_orderdate
LIMIT 10
""" ),

STRUCT(4 AS q, r"""
SELECT
  o.o_orderpriority,
  COUNT(*) AS order_count
FROM `${SRC}.orders` AS o
WHERE
  o.o_orderdate >= DATE '1993-07-01'
  AND o.o_orderdate < DATE '1993-07-01' + INTERVAL 3 MONTH
  AND EXISTS (
    SELECT 1
    FROM `${SRC}.lineitem` AS l
    WHERE l.l_orderkey = o.o_orderkey
      AND l.l_commitdate < l.l_receiptdate
  )
GROUP BY
  o.o_orderpriority
ORDER BY
  o.o_orderpriority
""" ),
STRUCT(5 AS q, r"""
SELECT
  n.n_name,
  SUM(l.l_extendedprice * (1 - l.l_discount)) AS revenue
FROM `${SRC}.customer` c
JOIN `${SRC}.orders` o
  ON c.c_custkey = o.o_custkey
JOIN `${SRC}.lineitem` l
  ON l.l_orderkey = o.o_orderkey
JOIN `${SRC}.supplier` s
  ON l.l_suppkey = s.s_suppkey
JOIN `${SRC}.nation` n
  ON s.s_nationkey = n.n_nationkey
JOIN `${SRC}.region` r
  ON n.n_regionkey = r.r_regionkey
WHERE
  r.r_name = 'ASIA'
  AND o.o_orderdate >= DATE '1994-01-01'
  AND o.o_orderdate < DATE_ADD(DATE '1994-01-01', INTERVAL 1 YEAR)
GROUP BY n.n_name
ORDER BY revenue DESC
""" ),

STRUCT(6 AS q, r"""
SELECT
  SUM(l.l_extendedprice * l.l_discount) AS revenue
FROM `${SRC}.lineitem` AS l
WHERE
  l.l_shipdate >= DATE '1994-01-01'
  AND l.l_shipdate < DATE_ADD(DATE '1994-01-01', INTERVAL 1 YEAR)
  AND l.l_discount BETWEEN 0.05 AND 0.07
  AND l.l_quantity < 24
""" ),

STRUCT(7 AS q, r"""
SELECT
  shipping.supp_nation,
  shipping.cust_nation,
  shipping.l_year,
  SUM(shipping.volume) AS revenue
FROM (
  SELECT
    n1.n_name AS supp_nation,
    n2.n_name AS cust_nation,
    EXTRACT(YEAR FROM l.l_shipdate) AS l_year,
    l.l_extendedprice * (1 - l.l_discount) AS volume
  FROM `${SRC}.supplier`  AS s
  JOIN `${SRC}.lineitem`  AS l ON s.s_suppkey   = l.l_suppkey
  JOIN `${SRC}.orders`    AS o ON o.o_orderkey  = l.l_orderkey
  JOIN `${SRC}.customer`  AS c ON c.c_custkey   = o.o_custkey
  JOIN `${SRC}.nation`    AS n1 ON s.s_nationkey = n1.n_nationkey
  JOIN `${SRC}.nation`    AS n2 ON c.c_nationkey = n2.n_nationkey
  WHERE
    ((n1.n_name = 'FRANCE'  AND n2.n_name = 'GERMANY') OR
     (n1.n_name = 'GERMANY' AND n2.n_name = 'FRANCE'))
    AND l.l_shipdate BETWEEN DATE '1995-01-01' AND DATE '1996-12-31'
) AS shipping
GROUP BY
  supp_nation, cust_nation, l_year
ORDER BY
  supp_nation, cust_nation, l_year
""" ),

STRUCT(8 AS q, r"""
SELECT
  o_year,
  SUM(CASE WHEN nation = 'BRAZIL' THEN volume ELSE 0 END) / SUM(volume) AS mkt_share
FROM (
  SELECT
    EXTRACT(YEAR FROM o.o_orderdate) AS o_year,
    l.l_extendedprice * (1 - l.l_discount) AS volume,
    n2.n_name AS nation
  FROM `${SRC}.part`      AS p
  JOIN `${SRC}.lineitem`  AS l ON p.p_partkey   = l.l_partkey
  JOIN `${SRC}.supplier`  AS s ON s.s_suppkey   = l.l_suppkey
  JOIN `${SRC}.orders`    AS o ON l.l_orderkey  = o.o_orderkey
  JOIN `${SRC}.customer`  AS c ON o.o_custkey   = c.c_custkey
  JOIN `${SRC}.nation`    AS n1 ON c.c_nationkey = n1.n_nationkey
  JOIN `${SRC}.region`    AS r  ON n1.n_regionkey = r.r_regionkey
  JOIN `${SRC}.nation`    AS n2 ON s.s_nationkey = n2.n_nationkey
  WHERE
    r.r_name = 'AMERICA'
    AND o.o_orderdate BETWEEN DATE '1995-01-01' AND DATE '1996-12-31'
    AND p.p_type = 'ECONOMY ANODIZED STEEL'
) AS all_nations
GROUP BY o_year
ORDER BY o_year
""" ),


-- Q9
STRUCT(9 AS q, r"""
SELECT
  n.n_name AS nation,
  EXTRACT(YEAR FROM o.o_orderdate) AS o_year,
  SUM(l.l_extendedprice * (1 - l.l_discount) - ps.ps_supplycost * l.l_quantity) AS sum_profit
FROM `${SRC}.lineitem` l
JOIN `${SRC}.orders`   o  ON o.o_orderkey = l.l_orderkey
JOIN `${SRC}.partsupp` ps ON ps.ps_suppkey = l.l_suppkey AND ps.ps_partkey = l.l_partkey
JOIN `${SRC}.supplier` s  ON s.s_suppkey = l.l_suppkey
JOIN `${SRC}.nation`   n  ON s.s_nationkey = n.n_nationkey
JOIN `${SRC}.part`     p  ON p.p_partkey = l.l_partkey
WHERE p.p_name LIKE '%green%'
GROUP BY nation, o_year
ORDER BY nation, o_year DESC
"""),

-- Q10
STRUCT(10 AS q, r"""
SELECT
  c.c_custkey,
  c.c_name,
  SUM(l.l_extendedprice * (1 - l.l_discount)) AS revenue,
  c.c_acctbal,
  n.n_name,
  c.c_address,
  c.c_phone,
  c.c_comment
FROM `${SRC}.customer` c
JOIN `${SRC}.orders`   o ON c.c_custkey = o.o_custkey
JOIN `${SRC}.lineitem` l ON l.l_orderkey = o.o_orderkey
JOIN `${SRC}.nation`   n ON c.c_nationkey = n.n_nationkey
WHERE
  o.o_orderdate >= DATE '1993-10-01'
  AND o.o_orderdate < DATE_ADD(DATE '1993-10-01', INTERVAL 3 MONTH)
  AND l.l_returnflag = 'R'
GROUP BY
  c.c_custkey, c.c_name, c.c_acctbal, n.n_name, c.c_address, c.c_phone, c.c_comment
ORDER BY revenue DESC
"""),

-- Q11
STRUCT(11 AS q, r"""
SELECT
  ps.ps_partkey,
  SUM(ps.ps_supplycost * ps.ps_availqty) AS value
FROM `${SRC}.partsupp` ps
JOIN `${SRC}.supplier` s ON ps.ps_suppkey = s.s_suppkey
JOIN `${SRC}.nation`   n ON s.s_nationkey = n.n_nationkey
WHERE n.n_name = 'GERMANY'
GROUP BY ps.ps_partkey
HAVING
  SUM(ps.ps_supplycost * ps.ps_availqty) > (
    SELECT SUM(ps2.ps_supplycost * ps2.ps_availqty) * 0.0001
    FROM `${SRC}.partsupp` ps2
    JOIN `${SRC}.supplier` s2 ON ps2.ps_suppkey = s2.s_suppkey
    JOIN `${SRC}.nation`   n2 ON s2.s_nationkey = n2.n_nationkey
    WHERE n2.n_name = 'GERMANY'
  )
ORDER BY value DESC
"""),

STRUCT(12 AS q, r"""
SELECT
  l.l_shipmode,
  SUM(
    CASE
      WHEN o.o_orderpriority IN ('1-URGENT', '2-HIGH') THEN 1
      ELSE 0
    END
  ) AS high_line_count,
  SUM(
    CASE
      WHEN o.o_orderpriority NOT IN ('1-URGENT', '2-HIGH') THEN 1
      ELSE 0
    END
  ) AS low_line_count
FROM `${SRC}.orders` o
JOIN `${SRC}.lineitem` l
  ON o.o_orderkey = l.l_orderkey
WHERE
  l.l_shipmode IN ('MAIL', 'SHIP')
  AND l.l_commitdate < l.l_receiptdate
  AND l.l_shipdate < l.l_commitdate
  AND l.l_receiptdate >= DATE '1994-01-01'
  AND l.l_receiptdate < DATE_ADD(DATE '1994-01-01', INTERVAL 1 YEAR)
GROUP BY l.l_shipmode
ORDER BY l.l_shipmode
""" ),
STRUCT(13 AS q, r"""
SELECT
  c_count,
  COUNT(*) AS custdist
FROM (
  SELECT
    c.c_custkey,
    COUNT(o.o_orderkey) AS c_count
  FROM `${SRC}.customer` c
  LEFT JOIN `${SRC}.orders` o
    ON c.c_custkey = o.o_custkey
   AND o.o_comment NOT LIKE '%special%requests%'
  GROUP BY c.c_custkey
) AS c_orders
GROUP BY c_count
ORDER BY custdist DESC, c_count DESC
""" ),
STRUCT(14 AS q, r"""
SELECT
  100.00 *
  SUM(
    CASE
      WHEN p.p_type LIKE 'PROMO%' THEN l.l_extendedprice * (1 - l.l_discount)
      ELSE 0
    END
  ) / SUM(l.l_extendedprice * (1 - l.l_discount)) AS promo_revenue
FROM `${SRC}.lineitem` l
JOIN `${SRC}.part` p
  ON l.l_partkey = p.p_partkey
WHERE
  l.l_shipdate >= DATE '1995-09-01'
  AND l.l_shipdate < DATE_ADD(DATE '1995-09-01', INTERVAL 1 MONTH)
""" ),
STRUCT(15 AS q, r"""
WITH revenue0 AS (
  SELECT
    l.l_suppkey AS supplier_no,
    SUM(l.l_extendedprice * (1 - l.l_discount)) AS total_revenue
  FROM `${SRC}.lineitem` l
  WHERE
    l.l_shipdate >= DATE '1996-01-01'
    AND l.l_shipdate < DATE_ADD(DATE '1996-01-01', INTERVAL 3 MONTH)
  GROUP BY l.l_suppkey
)
SELECT
  s.s_suppkey,
  s.s_name,
  s.s_address,
  s.s_phone,
  r.total_revenue
FROM `${SRC}.supplier` s
JOIN revenue0 r
  ON s.s_suppkey = r.supplier_no
WHERE
  r.total_revenue = (SELECT MAX(total_revenue) FROM revenue0)
ORDER BY s.s_suppkey
""" ),
STRUCT(16 AS q, r"""
SELECT
  p.p_brand,
  p.p_type,
  p.p_size,
  COUNT(DISTINCT ps.ps_suppkey) AS supplier_cnt
FROM `${SRC}.partsupp` ps
JOIN `${SRC}.part` p
  ON p.p_partkey = ps.ps_partkey
WHERE
  p.p_brand <> 'Brand#45'
  AND p.p_type NOT LIKE 'MEDIUM POLISHED%'
  AND p.p_size IN (49, 14, 23, 45, 19, 3, 36, 9)
  AND ps.ps_suppkey NOT IN (
    SELECT s.s_suppkey
    FROM `${SRC}.supplier` s
    WHERE s.s_comment LIKE '%Customer%Complaints%'
  )
GROUP BY p.p_brand, p.p_type, p.p_size
ORDER BY supplier_cnt DESC, p.p_brand, p.p_type, p.p_size
""" ),
STRUCT(17 AS q, r"""
SELECT
  SUM(l.l_extendedprice) / 7.0 AS avg_yearly
FROM `${SRC}.lineitem` l
JOIN `${SRC}.part` p
  ON p.p_partkey = l.l_partkey
WHERE
  p.p_brand = 'Brand#23'
  AND p.p_container = 'MED BOX'
  AND l.l_quantity < (
    SELECT
      0.2 * AVG(l2.l_quantity)
    FROM `${SRC}.lineitem` l2
    WHERE l2.l_partkey = p.p_partkey
  )
""" ),

STRUCT(18 AS q, r"""
SELECT
  c.c_name,
  c.c_custkey,
  o.o_orderkey,
  o.o_orderdate,
  o.o_totalprice,
  SUM(l.l_quantity) AS sum_qty
FROM `${SRC}.customer` c
JOIN `${SRC}.orders` o
  ON c.c_custkey = o.o_custkey
JOIN `${SRC}.lineitem` l
  ON o.o_orderkey = l.l_orderkey
WHERE
  o.o_orderkey IN (
    SELECT l2.l_orderkey
    FROM `${SRC}.lineitem` l2
    GROUP BY l2.l_orderkey
    HAVING SUM(l2.l_quantity) > 300
  )
GROUP BY
  c.c_name,
  c.c_custkey,
  o.o_orderkey,
  o.o_orderdate,
  o.o_totalprice
ORDER BY
  o.o_totalprice DESC,
  o.o_orderdate
"""),
STRUCT(19 AS q, r"""
SELECT
  SUM(l.l_extendedprice * (1 - l.l_discount)) AS revenue
FROM `${SRC}.lineitem` l
JOIN `${SRC}.part` p
  ON p.p_partkey = l.l_partkey
WHERE
  (
    p.p_brand = 'Brand#12'
    AND p.p_container IN ('SM CASE', 'SM BOX', 'SM PACK', 'SM PKG')
    AND l.l_quantity BETWEEN 1 AND 11
    AND p.p_size BETWEEN 1 AND 5
    AND l.l_shipmode IN ('AIR', 'AIR REG')
    AND l.l_shipinstruct = 'DELIVER IN PERSON'
  )
  OR
  (
    p.p_brand = 'Brand#23'
    AND p.p_container IN ('MED BAG', 'MED BOX', 'MED PKG', 'MED PACK')
    AND l.l_quantity BETWEEN 10 AND 20
    AND p.p_size BETWEEN 1 AND 10
    AND l.l_shipmode IN ('AIR', 'AIR REG')
    AND l.l_shipinstruct = 'DELIVER IN PERSON'
  )
  OR
  (
    p.p_brand = 'Brand#34'
    AND p.p_container IN ('LG CASE', 'LG BOX', 'LG PACK', 'LG PKG')
    AND l.l_quantity BETWEEN 20 AND 30
    AND p.p_size BETWEEN 1 AND 15
    AND l.l_shipmode IN ('AIR', 'AIR REG')
    AND l.l_shipinstruct = 'DELIVER IN PERSON'
  )
""" ),
STRUCT(20 AS q, r"""
SELECT
  s.s_name,
  s.s_address
FROM `${SRC}.supplier` s
JOIN `${SRC}.nation` n
  ON s.s_nationkey = n.n_nationkey
WHERE
  s.s_suppkey IN (
    SELECT ps.ps_suppkey
    FROM `${SRC}.partsupp` ps
    WHERE
      ps.ps_partkey IN (
        SELECT p.p_partkey
        FROM `${SRC}.part` p
        WHERE p.p_name LIKE 'forest%'
      )
      AND ps.ps_availqty > (
        SELECT 0.5 * SUM(l.l_quantity)
        FROM `${SRC}.lineitem` l
        WHERE
          l.l_partkey = ps.ps_partkey
          AND l.l_suppkey = ps.ps_suppkey
          AND l.l_shipdate >= DATE '1994-01-01'
          AND l.l_shipdate < DATE_ADD(DATE '1994-01-01', INTERVAL 1 YEAR)
      )
  )
  AND n.n_name = 'CANADA'
ORDER BY s.s_name
""" ),
STRUCT(21 AS q, r"""
SELECT
  s.s_name,
  COUNT(*) AS numwait
FROM `${SRC}.supplier` s
JOIN `${SRC}.nation` n
  ON s.s_nationkey = n.n_nationkey
JOIN `${SRC}.lineitem` l1
  ON s.s_suppkey = l1.l_suppkey
JOIN `${SRC}.orders` o
  ON o.o_orderkey = l1.l_orderkey
WHERE
  o.o_orderstatus = 'F'
  AND l1.l_receiptdate > l1.l_commitdate
  AND EXISTS (
    SELECT 1
    FROM `${SRC}.lineitem` l2
    WHERE
      l2.l_orderkey = l1.l_orderkey
      AND l2.l_suppkey <> l1.l_suppkey
  )
  AND NOT EXISTS (
    SELECT 1
    FROM `${SRC}.lineitem` l3
    WHERE
      l3.l_orderkey = l1.l_orderkey
      AND l3.l_suppkey <> l1.l_suppkey
      AND l3.l_receiptdate > l3.l_commitdate
  )
  AND n.n_name = 'SAUDI ARABIA'
GROUP BY s.s_name
ORDER BY numwait DESC, s.s_name
""" ),
STRUCT(22 AS q, r"""
WITH candidates AS (
  SELECT
    SUBSTR(c.c_phone, 1, 2) AS cntrycode,
    c.c_acctbal,
    c.c_custkey
  FROM `${SRC}.customer` c
  WHERE
    SUBSTR(c.c_phone, 1, 2) IN ('13','31','23','29','30','18','17')
),
avg_pos AS (
  SELECT
    AVG(c_acctbal) AS avg_acctbal
  FROM candidates
  WHERE c_acctbal > 0.00
)
SELECT
  c.cntrycode,
  COUNT(*) AS numcust,
  SUM(c.c_acctbal) AS totacctbal
FROM candidates c
CROSS JOIN avg_pos a
WHERE
  c.c_acctbal > a.avg_acctbal
  AND NOT EXISTS (
    SELECT 1
    FROM `${SRC}.orders` o
    WHERE o.o_custkey = c.c_custkey
  )
GROUP BY c.cntrycode
ORDER BY c.cntrycode
""" )


  ]);

  -- Loop: alle Queries ausführen
  FOR rec IN (SELECT q, sql FROM queries ORDER BY q) DO
    SET start_time = CURRENT_TIMESTAMP();
    SET sql_text   = REPLACE(rec.sql, '${SRC}', SRC);   -- Platzhalter ersetzen
    EXECUTE IMMEDIATE sql_text;
    SET end_time   = CURRENT_TIMESTAMP();
    SET duration_ms = TIMESTAMP_DIFF(end_time, start_time, MILLISECOND);

    -- Ergebnis in Benchmark-Tabelle schreiben
    INSERT INTO `bachelorarbeit-477819.benchmark.tpchsf100_results`
    VALUES (dataset_name, rec.q, duration_ms, CURRENT_TIMESTAMP());
  END FOR;
END;
