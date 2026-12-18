"""Project per-image LLD selection without duplicating the pinned symbol table."""
from inventory_selection import validate_selection
from inventory_store import require


def append_selection(graph, origin, image):
    """Keep offers separate from loads and loads separate from live definitions."""
    validate_selection(image, image.get("entryModule"))
    if "selection" not in image:
        return
    selection = image["selection"]
    exe = "artifact:" + image["exe"]
    direct = set(selection["direct"])
    loaded = direct | {row["object"] for row in selection["extracted"]}
    live = {obj for obj, symbols in selection["providers"].items() if symbols}
    discarded = set(selection["discarded"])
    contributing = {obj["object"] for obj in image["objects"] if obj["contributesSections"]}
    require(live <= contributing <= loaded and discarded == loaded - contributing
            and len(discarded) == len(selection["discarded"]),
            "inconsistent live or discarded objects")
    for obj in selection["direct"]:
        graph.append(origin, "direct-object", exe, "artifact:" + obj)
    for row in selection["extracted"]:
        graph.append(origin, "extracted-member", "artifact:" + row["archive"], "artifact:" + row["object"])
    for archive, obj in selection["unextracted"]:
        graph.append(origin, "unextracted-member", "artifact:" + archive, "artifact:" + obj)
    for obj in selection["discarded"]:
        graph.append(origin, "discarded-object", exe, "artifact:" + obj)
    for obj in sorted(live):
        graph.append(origin, "selected-provider", exe, "artifact:" + obj)
    for member in image["modules"]:
        obj = member["selectedObject"]
        require(obj in live, "initializer without a selected provider")
        graph.append(origin, "initializer", exe, "artifact:" + obj)
