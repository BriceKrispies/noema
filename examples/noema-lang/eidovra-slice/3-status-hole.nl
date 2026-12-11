module eid.impl.

def $status.line :: arrow(str, [], str).
$status.line(Mode) := hole(str, "statusbar-format-undecided").

def $status.root :: arrow(str, [], str).
$status.root(Mode) := app(ref($status.line), Mode).
