# frozen_string_literal: true

# An application's tables whose rows name sesam's invitations, by what
# they show of a foreign key: the SQL making each, run on a database
# holding alice's invitation (id 1), which a migration withdraws, and
# bob's (id 2), which it keeps.
module KeyActionsTables
    CASCADE = <<~SQL
        CREATE TABLE greets (id INTEGER PRIMARY KEY,
            invite INTEGER REFERENCES invites (id) ON DELETE CASCADE);
        CREATE TABLE replies (greet INTEGER
            REFERENCES greets (id) ON DELETE CASCADE);
        INSERT INTO greets SELECT id, id FROM invites;
        INSERT INTO replies SELECT id FROM greets;
    SQL

    # The second's default names bob's.
    SET = <<~SQL
        CREATE TABLE greets (said TEXT,
            nulled INTEGER REFERENCES invites ON DELETE SET NULL,
            defaulted INTEGER DEFAULT (1 + 1)
                REFERENCES invites ON DELETE SET DEFAULT);
        INSERT INTO greets SELECT user, id, id FROM invites;
    SQL

    # Rows of one table under each other, down to one naming the first,
    # and one naming itself; then two tables naming each other.
    CYCLES = <<~SQL
        CREATE TABLE notes (id INTEGER PRIMARY KEY,
            invite INTEGER REFERENCES invites ON DELETE CASCADE,
            under INTEGER REFERENCES notes ON DELETE CASCADE);
        INSERT INTO notes VALUES (1, 1, 13), (11, NULL, 1), (12, NULL, 11),
            (13, NULL, 12), (2, 2, NULL), (21, NULL, 2), (99, NULL, 99);
        CREATE TABLE cats (id INTEGER PRIMARY KEY, dog INTEGER
            REFERENCES dogs ON DELETE CASCADE);
        CREATE TABLE dogs (id INTEGER PRIMARY KEY,
            invite INTEGER REFERENCES invites ON DELETE CASCADE,
            cat INTEGER REFERENCES cats ON DELETE CASCADE);
        INSERT INTO cats VALUES (1, 1), (2, 2), (3, 3);
        INSERT INTO dogs VALUES (1, 1, NULL), (2, NULL, 1), (3, 2, NULL);
    SQL

    # Keys of two columns, one naming no column of its parent's, on a
    # table without rowid, under names to quote and in another case.
    COMPOSITE = <<~SQL
        CREATE TABLE "my ""greets""" ("the user" TEXT, "order" INTEGER,
            invite INTEGER REFERENCES "INVITES" ("ID") ON DELETE CASCADE,
            PRIMARY KEY ("the user", "order")) WITHOUT ROWID;
        CREATE TABLE replies (n INTEGER, u TEXT, "from" TEXT DEFAULT 'x',
            FOREIGN KEY (u, n) REFERENCES "My ""greets""" ON DELETE CASCADE,
            FOREIGN KEY ("from", n)
                REFERENCES "my ""greets""" ("the user", "order")
                ON DELETE SET NULL);
        INSERT INTO "my ""greets""" SELECT user, 7, id FROM invites;
        INSERT INTO "my ""greets""" VALUES ('carol', 7, NULL);
        INSERT INTO replies VALUES (7, 'alice', NULL), (7, 'bob', NULL),
            (7, 'carol', 'alice'), (8, NULL, 'alice');
    SQL

    # A column of no type naming a number, and one minding no case
    # naming one that does.
    COMPARED = <<~SQL
        CREATE TABLE codes (code TEXT PRIMARY KEY,
            invite REFERENCES invites ON DELETE CASCADE);
        CREATE TABLE uses (n INTEGER, code TEXT COLLATE NOCASE
            REFERENCES codes ON DELETE CASCADE);
        INSERT INTO codes VALUES ('abc', '1'), ('ABC', 2);
        INSERT INTO uses VALUES (1, 'abc'), (2, 'ABC');
    SQL

    # Triggers on the rows deleted and changed, one writing the table
    # it is on.
    TRIGGERS = <<~SQL
        CREATE TABLE log (said TEXT);
        CREATE TABLE greets (invite INTEGER PRIMARY KEY
            REFERENCES invites ON DELETE CASCADE);
        CREATE TABLE seen (n INTEGER DEFAULT 0, invite INTEGER
            REFERENCES invites ON DELETE SET NULL);
        INSERT INTO greets SELECT id FROM invites;
        INSERT INTO seen (invite) SELECT id FROM invites;
        CREATE TRIGGER gone AFTER DELETE ON greets
            BEGIN INSERT INTO log VALUES ('greet ' || OLD.invite); END;
        CREATE TRIGGER left_behind AFTER DELETE ON invites BEGIN
            INSERT INTO log SELECT 'left ' || count(*) FROM greets; END;
        CREATE TRIGGER touched AFTER UPDATE ON seen
            BEGIN UPDATE seen SET n = n + 1 WHERE rowid = NEW.rowid; END;
    SQL

    ALL = { cascade: CASCADE, set: SET, cycles: CYCLES, composite: COMPOSITE,
            compared: COMPARED, triggers: TRIGGERS }.freeze

    # A key that keeps the row it names, by its action.
    def self.keeping(action) = <<~SQL
        CREATE TABLE greets (invite INTEGER
            REFERENCES invites (id) ON DELETE #{action});
        INSERT INTO greets SELECT id FROM invites;
    SQL
end
