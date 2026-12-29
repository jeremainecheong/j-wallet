import json
import unittest

import check_queries


class CheckQueries(unittest.TestCase):
    def test_a_table_looks_large_and_only_a_few_columns_repeat_themselves(self):
        sql = check_queries.grow(["orders\torders\tid\tuuid\n", "orders\torders\tstatus\ttext\n"])
        stats = json.loads(sql.split("INJECT STATISTICS '")[1].split("';")[0])
        self.assertIn('ALTER TABLE orders."orders" INJECT', sql)
        self.assertEqual([(s["columns"], s["distinct_count"]) for s in stats], [(["id"], 2_000_000), (["status"], 8)])

    def test_a_reason_covers_its_paragraph(self):
        patterns = check_queries.allowed("# Small.\n^SELECT a$\n^SELECT b$\n")
        queries = ["SELECT a", "SELECT b", "SELECT c", '"SELECT ""d"""', "SELECT c"]
        self.assertEqual(check_queries.unexplained(queries, patterns), ['SELECT "d"', "SELECT c"])

    def test_an_exception_needs_a_reason(self):
        with self.assertRaises(SystemExit):
            check_queries.allowed("# Small.\n^SELECT a$\n\n^SELECT b$\n")


if __name__ == "__main__":
    unittest.main()
