#!/usr/bin/env python3
"""python3 db/test_check.py"""

import unittest

from check import problems


def found(sql, **options):
    return [f"{line} {why.split(':')[0]}" for line, why in problems(sql, **options)]


class CheckTest(unittest.TestCase):
    def test_adding_is_fine(self):
        self.assertEqual(
            found("""
            CREATE TABLE IF NOT EXISTS a.b (id UUID PRIMARY KEY, c STRING NOT NULL);
            ALTER TABLE a.c ADD COLUMN IF NOT EXISTS d STRING, ADD COLUMN IF NOT EXISTS e INT NOT NULL DEFAULT 0;
            CREATE OR REPLACE VIEW a.v AS SELECT 1;
            GRANT SELECT ON a.b TO someone;
        """),
            [],
        )

    def test_taking_away_breaks_the_live_version(self):
        for sql in [
            "ALTER TABLE a DROP COLUMN IF EXISTS b",
            "DROP TABLE IF EXISTS a",
            "DROP INDEX IF EXISTS a@b",
            "ALTER TABLE a RENAME TO b",
            "ALTER TABLE a ALTER COLUMN b SET NOT NULL",
            "ALTER TABLE a ALTER COLUMN b TYPE STRING",
            "ALTER TABLE a ALTER COLUMN b SET DATA TYPE STRING",
            "TRUNCATE a",
            "ALTER TABLE a ADD COLUMN IF NOT EXISTS b INT NOT NULL",
            "REVOKE SELECT ON a FROM b",
        ]:
            self.assertEqual(found(f"\n{sql};", breaking_only=True), ["2 breaking"], sql)

    def test_what_the_same_file_made_is_not_in_use_yet(self):
        self.assertEqual(
            found("""CREATE TABLE IF NOT EXISTS a.b (id INT);
            ALTER TABLE a.b ADD COLUMN IF NOT EXISTS c INT NOT NULL;
            REVOKE SELECT ON a.b FROM someone;"""),
            [],
        )
        self.assertEqual(
            found("CREATE TABLE IF NOT EXISTS a.b (id INT);\nREVOKE SELECT ON a.b, a.c FROM d;"), ["2 breaking"]
        )

    def test_every_statement_can_be_repeated(self):
        for sql in [
            "CREATE TABLE a (b INT)",
            "CREATE UNIQUE INDEX a ON b (c)",
            "ALTER TABLE a ADD COLUMN b INT",
            "ALTER TABLE a ADD CONSTRAINT b CHECK (c > 0)",
            "ALTER TABLE a DROP CONSTRAINT b",
            "INSERT INTO a VALUES (1)",
        ]:
            self.assertEqual(found(f"{sql};"), ["1 rerun"], sql)
        self.assertEqual(
            found("""ALTER TABLE a DROP CONSTRAINT IF EXISTS b;
            ALTER TABLE a ADD CONSTRAINT b CHECK (c > 0);
            INSERT INTO a VALUES (1) ON CONFLICT DO NOTHING;"""),
            [],
        )

    def test_comments_and_quoted_text_are_not_statements(self):
        self.assertEqual(found("-- DROP TABLE a; it's gone\nSELECT 'DROP TABLE a; -- no', 'it''s';"), [])

    def test_a_reason_covers_one_statement(self):
        self.assertEqual(
            found("-- safe: unused since 0100\nDROP TABLE IF EXISTS a;\nDROP TABLE IF EXISTS b;"), ["3 breaking"]
        )


if __name__ == "__main__":
    unittest.main()
