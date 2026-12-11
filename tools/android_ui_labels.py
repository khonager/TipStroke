"""Names exposed by the Android accessibility tree."""


def labels(node):
    names = {
        line.strip()
        for key in ("text", "content-desc")
        for line in node.get(key, "").splitlines()
        if line.strip()
    }
    if node.get("class") == "android.widget.Button":
        # Flutter combines the selected tip and button label in content-desc,
        # for example "Brushes · Direct round, Brushes".
        for tool in ("Brushes", "Eraser"):
            if any(name.startswith(f"{tool} · ") and name.endswith(f", {tool}") for name in names):
                names.add(tool)
        if any(name.startswith("Colors, ") for name in names):
            names.add("Colors")
    return names
