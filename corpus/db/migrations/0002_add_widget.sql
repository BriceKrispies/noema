-- apply: no (history: tools gained a frontend widget name)
-- Quarry 0002: tools.widget names a frontend module under web/src/widgets/.
-- NULL means "use ui.widgets.default". This file was written in two sittings,
-- on a Windows machine and then on a Linux one, so its line endings are mixed.
ALTER TABLE tools ADD COLUMN widget TEXT;
-- The first deployment also set the widget of every existing tool to NULL
-- explicitly, so that reporting code never had to test for a missing column.
UPDATE tools SET widget = NULL WHERE widget IS NULL;
-- Widgets are chosen per tool in the admin page; the list of known names lives
-- in the frontend, not in this database.
