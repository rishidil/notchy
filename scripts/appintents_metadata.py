#!/usr/bin/env python3
"""Writes Metadata.appintents for Notchy without Xcode.

Usage: appintents_metadata.py <intents.swiftconstvalues> <out/Metadata.appintents> <tools version>

Input: what the Swift compiler wrote about HomeLayoutIntents.swift (`-emit-const-values-path`): each App Intents type
with its mangled name, conformances and literal properties (titles, descriptions, parameters).
Output: extract.actionsdata + version.json, in the shape Xcode's metadata processor writes (modelled on shipping apps'
files) for the few shapes Notchy uses:
  - AppEntity structs with a String id, a literal typeDisplayRepresentation and a defaultQuery;
  - EntityQuery structs (entities(for:) + suggestedEntities, nothing more);
  - AppIntent / SetFocusFilterIntent structs with a literal title, an optional literal description, and @Parameter
    fields whose type is one of those entities (optional or not).
Anything else stops the build with a message: this script never guesses, because a wrong file means Shortcuts and
Focus silently don't show Notchy's actions.
"""
import json
import os
import sys

MODULE = "NotchIsland"
FOCUS = "com.apple.link.systemProtocol.FocusConfiguration"
# Every type the build expects. A new or renamed App Intents type must be added here on purpose.
EXPECTED = {"HomeLayoutEntity", "HomeLayoutQuery", "SetHomeLayoutIntent", "HomeLayoutFocusFilter"}
# EntityQuery with entities(for:) and suggestedEntities(): what shipping apps' files say for that shape.
QUERY_CAPABILITIES = 70


def fail(message):
    sys.stderr.write("error: App Intents metadata: %s\n" % message)
    sys.stderr.write("       Update scripts/appintents_metadata.py together with Sources/NotchIsland/HomeLayoutIntents.swift.\n")
    sys.exit(1)


def text(key):
    if not isinstance(key, str) or not key.strip():
        fail("expected a plain text literal, got %r" % (key,))
    return {"alternatives": [], "key": key}


WILDCARD = {"LNPlatformNameWildcard": {"introducedVersion": "*"}}
VISIBLE = {"assistantOnly": False, "isDiscoverable": True}


def short_name(full):
    prefix = MODULE + "."
    if not full.startswith(prefix) or "." in full[len(prefix):] or "<" in full:
        fail("type %r isn't a plain top-level type in %s" % (full, MODULE))
    return full[len(prefix):]


def flag(p, key):
    """The compiler writes flags as "true"/"false" strings (older ones as booleans)."""
    value = p.get(key)
    return value is True or value == "true"


def props(t):
    return {p["label"]: p for p in t.get("properties", [])}


def static_literal(t, label, optional=False):
    p = props(t).get(label)
    if p is None or not flag(p, "isStatic"):
        if optional:
            return None
        fail("%s has no static %s" % (t["typeName"], label))
    value = p.get("value")
    if not isinstance(value, str):
        fail("%s.%s must be a plain text literal (string interpolation and computed values can't be read)" % (t["typeName"], label))
    return value


def parameter_title(p):
    value = p.get("value") or {}
    for arg in value.get("arguments", []):
        if arg.get("label") == "title" and arg.get("valueKind") == "RawLiteral":
            return arg.get("value")
    return None


def main():
    if len(sys.argv) != 4:
        fail("usage: appintents_metadata.py <constvalues> <out dir> <tools version>")
    consts_path, out, tools = sys.argv[1:]
    try:
        consts = json.load(open(consts_path))
    except Exception as e:  # noqa: BLE001 - any read problem stops the build
        fail("couldn't read %s: %s" % (consts_path, e))
    if not isinstance(consts, list):
        fail("unexpected compiler output")

    entities, queries, actions = {}, {}, {}
    seen = set()
    for t in consts:
        name = short_name(t.get("typeName", ""))
        conf = set(t.get("conformances", []))
        if t.get("kind") != "struct":
            fail("%s must be a struct" % name)
        mangled = t.get("mangledTypeName")
        expected_mangled = "%d%s%d%sV" % (len(MODULE), MODULE, len(name), name)
        if mangled != expected_mangled:
            fail("%s's mangled name is %r, expected %r" % (name, mangled, expected_mangled))
        if name in seen:
            fail("%s appears twice" % name)
        seen.add(name)
        if "AppIntents.AppEntity" in conf:
            entities[name] = t
        elif "AppIntents.EntityQuery" in conf:
            unsupported = conf & {"AppIntents.EntityStringQuery", "AppIntents.EnumerableEntityQuery",
                                  "AppIntents.EntityPropertyQuery", "AppIntents.UniqueAppEntityQuery"}
            if unsupported:
                fail("%s uses %s, which this script doesn't describe" % (name, ", ".join(sorted(unsupported))))
            queries[name] = t
        elif "AppIntents.AppIntent" in conf:
            actions[name] = t
        else:
            fail("%s is an App Intents type this script doesn't describe (%s)" % (name, ", ".join(sorted(conf))))

    if seen != EXPECTED:
        fail("found %s, expected exactly %s" % (sorted(seen), sorted(EXPECTED)))

    entity_docs = {}
    for name, t in entities.items():
        p = props(t)
        if p.get("id", {}).get("type") != "Swift.String":
            fail("%s needs a String id" % name)
        query = (p.get("defaultQuery") or {}).get("value") or {}
        query_name = short_name(query.get("type", "")) if query.get("type") else None
        if query_name not in queries:
            fail("%s's defaultQuery must be one of %s" % (name, sorted(queries)))
        entity_docs[name] = {
            "assistantDefinedSchemas": [], "availabilityAnnotations": WILDCARD,
            "defaultQueryIdentifier": "%s.%s" % (MODULE, query_name),
            "displayTypeName": text(static_literal(t, "typeDisplayRepresentation")),
            "effectiveBundleIdentifiers": [], "entitySyncMetadata": {"entitySyncType": 0},
            "fullyQualifiedTypeName": t["typeName"], "mangledTypeName": t["mangledTypeName"],
            "mangledTypeNameByBundleIdentifier": {}, "properties": [], "requiredCapabilities": [],
            "systemProtocolMetadata": [], "systemProtocolMetadataV2": [], "transient": False, "typeName": name,
            "typeSpecificMetadata": [], "visibilityMetadata": VISIBLE,
        }

    query_docs = {}
    for name, t in queries.items():
        owners = [e for e, d in entity_docs.items() if d["defaultQueryIdentifier"] == "%s.%s" % (MODULE, name)]
        if len(owners) != 1:
            fail("%s must be the defaultQuery of exactly one entity" % name)
        query_docs[name] = {
            "availabilityAnnotations": WILDCARD, "capabilities": QUERY_CAPABILITIES, "defaultQueryForEntity": True,
            "effectiveBundleIdentifiers": [], "entityType": owners[0],
            "fullyQualifiedIdentifier": "%s.%s" % (MODULE, name), "identifier": name,
            "mangledTypeName": t["mangledTypeName"], "mangledTypeNameByBundleIdentifier": {}, "parameters": [],
            "queryType": name, "resultValueType": {"entity": {"wrapper": {"typeName": owners[0]}}},
            "sortingOptions": [], "visibilityMetadata": VISIBLE,
        }

    action_docs = {}
    for name, t in actions.items():
        focus = "AppIntents.SetFocusFilterIntent" in t.get("conformances", [])
        parameters = []
        for p in t.get("properties", []):
            ptype = p.get("type", "")
            if flag(p, "isStatic") or flag(p, "isComputed") or not ptype.startswith("AppIntents.IntentParameter<") or not p["label"].startswith("_"):
                continue
            inner = ptype[len("AppIntents.IntentParameter<"):-1]
            optional = inner.startswith("Swift.Optional<")
            if optional:
                inner = inner[len("Swift.Optional<"):-1]
            entity = short_name(inner) if inner.startswith(MODULE + ".") else None
            if entity not in entity_docs:
                fail("%s.%s has type %s; only this module's entities are described" % (name, p["label"][1:], inner))
            title = parameter_title(p)
            parameters.append({
                "capabilities": 0, "dynamicOptionsSupport": 2, "inputConnectionBehavior": 0, "isInput": False,
                "isOptional": optional, "name": p["label"][1:], "resolvableInputTypes": [], "title": text(title),
                "typeSpecificMetadata": [], "valueType": {"entity": {"wrapper": {"typeName": entity}}},
            })
        if not parameters:
            fail("%s has no parameters" % name)
        if focus and any(not p["isOptional"] for p in parameters):
            fail("%s is a Focus filter: its parameters must be optional (the system clears them when the Focus ends)" % name)
        protocol = [FOCUS, {"empty": {}}] if focus else []
        doc = {
            "assistantDefinedSchemaTraits": [], "assistantDefinedSchemas": [], "authenticationPolicy": 0,
            "availabilityAnnotations": WILDCARD, "effectiveBundleIdentifiers": [],
            "fullyQualifiedTypeName": t["typeName"], "identifier": name, "isAuthPolExplicit": False,
            "isDiscoverable": True, "mangledTypeName": t["mangledTypeName"], "mangledTypeNameByBundleIdentifier": {},
            "mangledTypeNameByBundleIdentifierV2": {}, "mangledTypeNameV2": t["mangledTypeName"],
            "openAppWhenRun": False, "outputFlags": 0, "parameters": parameters, "presentationStyle": 0,
            "requiredCapabilities": [], "supportedModes": 1, "systemProtocolMetadata": protocol,
            "systemProtocolMetadataV2": protocol, "systemProtocols": [FOCUS] if focus else [],
            "title": text(static_literal(t, "title")), "typeSpecificMetadata": [], "visibilityMetadata": VISIBLE,
        }
        description = static_literal(t, "description", optional=True)
        if description is not None:
            doc["descriptionMetadata"] = {"descriptionText": text(description), "searchKeywords": []}
        action_docs[name] = doc

    if not any(FOCUS in a["systemProtocols"] for a in action_docs.values()):
        fail("no Focus filter found")

    document = {
        "actions": action_docs, "assistantEntities": [], "assistantIntentNegativePhrases": [], "assistantIntents": [],
        "autoShortcuts": [], "entities": entity_docs, "enums": [], "generator": {"name": "xcode-tools", "version": tools},
        "negativePhrases": [], "queries": query_docs, "shortcutTileColor": 14, "version": 1,
    }
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "extract.actionsdata"), "w") as f:
        json.dump(document, f, indent=2, sort_keys=True)
    with open(os.path.join(out, "version.json"), "w") as f:
        json.dump({"toolsVersion": tools, "version": "3.0"}, f, indent=2)
    print("Wrote %s (%d actions, %d entities)" % (out, len(action_docs), len(entity_docs)))


if __name__ == "__main__":
    main()
