#!/usr/bin/env python3
# =============================================================================
# src/agentic/datasources/render_tools_yaml.py
# Render an mcp-toolbox `tools.yaml` from the dev-bot datasources catalogue.
#
# Internal helper — never a primary entry point. datasources/install.sh and
# update.sh pipe `.devbot.global.jsonc`'s `datasources` object into it:
#
#     read_jsonc.py .devbot.global.jsonc datasources | render_tools_yaml.py
#
# One `source`, one tool and one `toolset` are emitted per datasource. The
# TOOLSET is the per-project scoping mechanism: harnesses connect to
# http://127.0.0.1:18510/mcp/<datasource>, so a project only ever sees the
# datasources it selected.
#
# Tool names are process-global in toolbox, so the generated tool name is
# namespaced `<datasource>_<tool>` — two `mysql` datasources would otherwise
# both claim `execute_sql`.
#
# The per-engine schema below is transcribed from mcp-toolbox's own prebuilt
# manifests (internal/prebuiltconfigs/tools/<engine>.yaml), which are the
# authoritative source field names and defaults.
# =============================================================================

import json
import os
import re
import sys
from typing import NoReturn

# (yaml_field, toolbox_env_var, default) — default None means REQUIRED.
# Toolbox reads a source's `queryParams` as a MAP, and it is the only place a
# connection timeout can live. Without one the driver dials on the OS default
# (~2 minutes for a host that silently drops packets), which hangs the
# gateway's startup — and makes the availability canary unattributable: it
# never becomes ready and never exits, so no culprit can be named and the
# source is neither dropped nor reported. The render then aborts forever.
#
# Verified against the pinned 1.11.0 image: with these, a firewalled host fails
# in ~2s and names itself. Units are per driver — the Go MySQL driver takes a
# duration (`2s`), pgx takes seconds (`2`).
#
# These MUST stay well under validate_catalogue.py's DEFAULT_TIMEOUT. The dial
# bound is what turns an unreachable host into a NAMED rejection; a budget
# shorter than it pre-empts the driver and the reason degrades to "did not
# become ready within Ns". Dial timeout answers "can we reach the host at all"
# (tens of milliseconds when it is up, so 2s is already generous); the budget
# answers "is it slow to become ready" (which is why the budget is the larger).
#
# One engine stays unbounded, deliberately and visibly: redis exposes no dial
# timeout in 1.11.0 — both `timeout` and `dialTimeout` are rejected as unknown
# fields — so a blackholed redis host can only be caught by the canary budget.
#
# mongodb is bounded too, but through a different door: it has no queryParams
# field, so its timeouts ride inside the URI (see the engine's
# `uri_timeout_params`).
# A blackholed host for either is bounded only by the canary's own deadline —
# which costs that whole deadline on every render. validate_catalogue.py still
# attributes it (by probing the source on its own), it just cannot do so
# cheaply. See docs/configuration.md.
ENGINES = {
    "mysql": {
        "type": "mysql",
        "fields": [
            ("host", "MYSQL_HOST", "localhost"),
            ("port", "MYSQL_PORT", "3306"),
            # Optional, defaulting to empty: one MySQL/MariaDB instance usually
            # holds several databases, and a source with no default schema can
            # still query all of them by qualifying names (SELECT ... FROM db.t).
            # Required fields (no default) gate inclusion; see available_catalogue.
            ("database", "MYSQL_DATABASE", ""),
            ("user", "MYSQL_USER", None),
            ("password", "MYSQL_PASSWORD", None),
        ],
        # Go MySQL driver dial timeout — see the queryParams note above.
        "query_params": {"timeout": "2s"},
        "tool": {
            "name": "execute_sql",
            "type": "mysql-execute-sql",
            "description": "Execute a single SQL statement.",
        },
    },
    "postgres": {
        "type": "postgres",
        "fields": [
            ("host", "POSTGRES_HOST", "localhost"),
            ("port", "POSTGRES_PORT", "5432"),
            ("database", "POSTGRES_DATABASE", None),
            ("user", "POSTGRES_USER", None),
            ("password", "POSTGRES_PASSWORD", None),
        ],
        # pgx connect timeout, in SECONDS — see the queryParams note above.
        "query_params": {"connect_timeout": "2"},
        "tool": {
            "name": "execute_sql",
            "type": "postgres-execute-sql",
            "description": "Execute a single SQL statement.",
        },
    },
    # SQLite is here for the same reason it is useful to operators: it needs no
    # server and no credentials, which makes it the only engine the module can
    # exercise end to end inside the test suite.
    "sqlite": {
        "type": "sqlite",
        "fields": [
            ("database", "SQLITE_DATABASE", None),
        ],
        "tool": {
            "name": "execute_sql",
            "type": "sqlite-execute-sql",
            "description": "Execute a single SQL statement.",
        },
    },
    "mongodb": {
        "type": "mongodb",
        "fields": [
            # The whole connection lives in the URI, credentials included —
            # hence a ${VAR} reference for it in practice.
            ("uri", "MONGODB_URI", None),
            # Tool-level: mongodb-aggregate requires a database, so one mongo
            # datasource covers ONE database (unlike mysql, whose source may
            # have no default schema). `collection` is deliberately not set, so
            # it stays a runtime parameter the agent chooses.
            ("database", "MONGODB_DATABASE", None, "tool"),
        ],
        # The driver's dial bound has to ride INSIDE the URI: the source has no
        # timeout field of its own (`timeout:` is rejected as unknown), and the
        # driver's default server selection is 30s — far past the canary budget,
        # which made an unreachable host unattributable. Dial is 2s like the SQL
        # engines; selection is 5s so Atlas topology discovery fits.
        #
        # _uri_timeout_suffix appends these and SKIPS any the URI already sets,
        # so putting `serverSelectionTimeoutMS` in your own URI (or in the
        # variable behind it) is the escape hatch for a cluster that
        # legitimately needs longer.
        "uri_timeout_params": {
            "connectTimeoutMS": "2000",
            "serverSelectionTimeoutMS": "5000",
        },
        "tool": {
            "name": "aggregate",
            "type": "mongodb-aggregate",
            "description": "Run a MongoDB aggregation pipeline against a collection.",
        },
        # The free-form surface: the agent supplies the entire pipeline, which
        # toolbox renders straight into the payload. Appended verbatim — this
        # is the one place a tool needs more than scalar key/values.
        #
        # An array parameter REQUIRES a fully-formed `items` (name, type AND
        # description): without it the image refuses the whole config with
        # "unable to parse 'items' field", which would take the shared gateway
        # down. `collection` is deliberately omitted — upstream documents that
        # it then has to be supplied at runtime, which is what lets the agent
        # choose the collection rather than pinning one.
        "tool_body": [
            "pipelinePayload: |",
            "  {{json .pipeline}}",
            "pipelineParams:",
            "  - name: pipeline",
            "    type: array",
            "    description: The aggregation pipeline, as a JSON array of stage documents.",
            "    items:",
            "      name: stage",
            "      type: map",
            "      description: One aggregation stage, for example a $match filter.",
        ],
    },
    "redis": {
        "type": "redis",
        "fields": [
            # A YAML SEQUENCE upstream, even for a single endpoint.
            ("address", "REDIS_ADDRESS", None),
            # Optional upstream, and to be OMITTED rather than emptied: the
            # redis source documents "omit this field if you do not have a
            # password", and an empty AUTH string is not the same as none.
            ("username", "REDIS_USERNAME", None, "source", True),
            ("password", "REDIS_PASSWORD", None, "source", True),
        ],
        "list_fields": frozenset({"REDIS_ADDRESS"}),
        "tool": {
            "name": "run",
            "type": "redis",
            "description": "Run a Redis command.",
        },
        # Redis has no free-form tool of its own: its `commands` list is fixed
        # at config time. But an ARRAY argument is flattened into the command,
        # so templating the whole command with one array parameter makes the
        # command NAME a runtime value too — which is what gives Redis the same
        # free-form surface the SQL engines have, rather than a menu of
        # hand-picked commands. Verified against the pinned image.
        "tool_body": [
            "commands:",
            "  - [$args]",
            "parameters:",
            "  - name: args",
            "    type: array",
            "    description: 'The command and its arguments, e.g. [\"GET\", \"some-key\"].'",
            "    items:",
            "      name: arg",
            "      type: string",
            "      description: One token — the command name first, then its arguments.",
        ],
    },
}

# -----------------------------------------------------------------------------
# Sidecar datasources
#
# A datasource whose `type` is not a toolbox engine is served by its OWN MCP
# server — a "sidecar" — instead of the shared gateway, because toolbox has no
# source for it (OpenSearch, S3). A sidecar is declared with the same `type` +
# `env` shape as any other datasource, so nothing new reaches the user: these
# renderers just route it differently. It has no toolbox source, tool or
# toolset, so it contributes no tools.yaml document.
#
# The entry supplies what the renderers need: `env` lists the variables the
# sidecar consumes, and render_compose builds the whole service from `image`,
# `command` and (for a first-party server) `build`.
# -----------------------------------------------------------------------------
# Sidecar credential discipline matches the engines': the container is handed
# NAMES whose values compose interpolates from the environment `devbot up`
# builds, so no value is written to disk. A sidecar that talks to AWS takes the
# standard credential variables rather than a profile — nothing mounts ~/.aws
# into it.
SIDECARS = {
    "opensearch": {
        "env": (
            "OPENSEARCH_URL",
            "AWS_REGION",
            "AWS_ACCESS_KEY_ID",
            "AWS_SECRET_ACCESS_KEY",
            "AWS_SESSION_TOKEN",
        ),
        # `image` names the versions.env key holding the runner image; every
        # {TOKEN} in the command is resolved from versions.env ({port} excepted).
        "image": "SIDECAR_UV_IMAGE",
        "command": [
            "uvx",
            "opensearch-mcp-server-py@{OPENSEARCH_MCP_VERSION}",
            "--transport",
            "stream",
            "--host",
            "127.0.0.1",
            "--port",
            "{port}",
        ],
    },
    "s3": {
        "env": (
            "AWS_REGION",
            "AWS_ACCESS_KEY_ID",
            "AWS_SECRET_ACCESS_KEY",
            "AWS_SESSION_TOKEN",
            "S3_MCP_MAX_GET_BYTES",
        ),
        # dev-bot's own read-only S3 server, built from its module directory so
        # the dependencies are baked in rather than re-resolved on every start.
        "image": "S3_MCP_IMAGE",
        "build": "${DEV_BOT_ROOT}/src/agentic/datasources/s3-mcp",
        "command": [
            "python",
            "server.py",
            "--host",
            "127.0.0.1",
            "--port",
            "{port}",
        ],
    },
}


def is_sidecar(spec: dict) -> bool:
    """Is this datasource served by its own MCP server rather than by toolbox?"""
    return isinstance(spec.get("type"), str) and spec["type"] in SIDECARS


# Datasource names become tool and toolset names, and a URL path segment.
NAME_RE = re.compile(r"^[a-z][a-z0-9-]*$")

# Names the rendered compose already uses: `datasources-mcp` is the toolbox
# service key, and a datasource called `mcp` would produce that same
# container_name. Either collision makes the whole compose file unparseable.
RESERVED_NAMES = frozenset({"mcp", "datasources-mcp"})

# A datasource's `env` VALUE is either a `${VAR}` REFERENCE to an environment
# variable or a LITERAL, written straight into the rendered config:
#
#     "MYSQL_HOST": "db.internal",              <- literal, reads well inline
#     "MYSQL_PASSWORD": "${HOTELS_DB_PASSWORD}" <- reference, never hits disk
#
# A reference must be the whole value: there is no interpolation inside a
# longer string, so a password containing "${" can never be mistaken for one.
# Toolbox substitutes a reference into the config text BEFORE parsing it, so
# the rendered field is a block scalar: a bare secret starting with '*' or '&'
# would read as a YAML alias and abort the whole gateway. The value itself
# still never reaches a file.
ENV_REF_RE = re.compile(r"^\$\{([A-Za-z_][A-Za-z0-9_]*)\}$")


def env_ref(value):
    """The referenced variable name, or None when the value is a literal."""
    if not isinstance(value, str):
        return None
    match = ENV_REF_RE.match(value)
    return match.group(1) if match else None


def on_macos() -> bool:
    """True on macOS, where Docker Desktop cannot do host networking.

    DATASOURCES_PLATFORM overrides the detection — the test seam that lets
    the suite exercise both network modes on one machine.
    """
    override = os.environ.get("DATASOURCES_PLATFORM")
    if override:
        return override == "darwin"
    return sys.platform == "darwin"


# The host-loopback literals a bridged container must be pointed away from, and
# the Docker Desktop name that reaches the host instead.
LOOPBACK_HOSTS = ("localhost", "127.0.0.1")
HOST_GATEWAY = "host.docker.internal"
# /etc/hosts pin; Desktop's DNS entry can NXDOMAIN.
HOST_GATEWAY_BINDING = HOST_GATEWAY + ":host-gateway"

# scheme://authority/rest. The authority ends at the first path, query or
# fragment delimiter; only the host tokens inside it may be rewritten.
URI_AUTHORITY_RE = re.compile(
    r"^([A-Za-z][A-Za-z0-9+.\-]*://)([^/?#]*)(.*)$", re.DOTALL
)


def _rewrite_uri_authority(uri: str) -> str:
    """Point a URI's loopback hosts at the Docker Desktop host gateway.

    The host is matched as a WHOLE authority token, so credentials and port
    survive untouched (`mongodb://user:pass@localhost:27017/db`), a longer name
    (`localhost.example`) is left alone, and a `//localhost` appearing later in
    the path or query is never mistaken for the host. A comma-separated host
    list is rewritten entry by entry; anything unrecognised is returned as-is.
    """
    match = URI_AUTHORITY_RE.match(uri)
    if not match:
        return uri
    scheme, authority, rest = match.groups()
    userinfo, at, hosts = authority.rpartition("@")
    entries, changed = [], False
    for entry in hosts.split(","):
        # partition, not rsplit: an IPv6 literal keeps its brackets intact and
        # simply never matches a loopback name, so it is passed through.
        host, colon, port = entry.partition(":")
        if host in LOOPBACK_HOSTS:
            host, changed = HOST_GATEWAY, True
        entries.append(host + colon + port)
    if not changed:
        return uri
    return scheme + userinfo + at + ",".join(entries) + rest


def _macos_loopback_rewrite(yaml_field: str, literal: str) -> str:
    """Point loopback literals at host.docker.internal on macOS.

    A bridge-networked container's `localhost` is itself, so a datasource
    declared against the host's loopback (a local mariadb, redis, mongodb)
    would connect to nothing. Docker Desktop resolves host.docker.internal to
    the host; Linux keeps host networking and never needs this. Only LITERALS
    are rewritten — a ${VAR} reference is resolved by toolbox inside the
    container, where the value is out of reach.
    """
    if not on_macos():
        return literal
    if yaml_field == "host" and literal in LOOPBACK_HOSTS:
        return HOST_GATEWAY
    if yaml_field == "address":
        for host in LOOPBACK_HOSTS:
            if literal == host or literal.startswith(host + ":"):
                return HOST_GATEWAY + literal[len(host):]
    if yaml_field == "uri":
        return _rewrite_uri_authority(literal)
    return literal


def _literal_text(value) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    return str(value)


def _default_text(yaml_field: str, default) -> str:
    """An engine default as emitted into the rendered config.

    The default is a literal toolbox resolves inside the container, so inside a
    bridged macOS container it needs the same loopback rewrite a declared
    literal gets. The `${VAR}` a default rides in is never touched — only the
    fallback value.
    """
    return _macos_loopback_rewrite(yaml_field, _literal_text(default))


def _yaml_scalar(value) -> str:
    """A single-quoted YAML scalar — a literal may contain ':', '#' or spaces."""
    return "'" + _literal_text(value).replace("'", "''") + "'"


# Upstream types these as numbers: a rendered string reaches the driver as a
# string, so the value is written bare.
NUMERIC_FIELDS = frozenset({"port"})

# A `${VAR}` reference is rendered as a literal block scalar — `|2-` plus the
# reference on an indented line — because toolbox substitutes the variable into
# the config text BEFORE parsing it. A plain or quoted scalar then breaks on
# whatever the value starts with ('*', '&', '!') or contains ('"', '\'); a
# block scalar takes any single-line value verbatim, and the `2` indent
# indicator keeps a leading space from being read as indentation.
REF_BLOCK = "|2-"


def _literal_value(yaml_field: str, literal: str) -> str:
    """A literal: bare when it is a number, quoted otherwise."""
    if yaml_field in NUMERIC_FIELDS and literal.isdigit():
        return literal
    return _yaml_scalar(literal)


def field_parts(field) -> tuple:
    """(yaml_field, env_var, default, where, optional).

    `where` says which document the field belongs to: the `source` (a
    connection parameter) or the `tool` (a tool-level parameter — MongoDB's
    `database`, which its aggregate tool requires). Fields are declared as
    3-tuples and default to the source; a 4th element marks a tool field.

    `optional` means: when the datasource does not declare it, OMIT it rather
    than emitting a bare `${VAR}`. That distinction matters — toolbox treats an
    emitted `${VAR}` as a hard requirement, and for a field like redis
    `password` an empty value is not the same as an absent one.
    """
    yaml_field, engine_var = field[0], field[1]
    default = field[2] if len(field) > 2 else None
    where = field[3] if len(field) > 3 else "source"
    optional = field[4] if len(field) > 4 else False
    return yaml_field, engine_var, default, where, optional

# Every key a datasource definition may carry. `mcp_timeout_ms` is the MCP
# client's per-datasource request timeout (milliseconds); it shapes the harness
# manifest init.sh writes, never the gateway's tools.yaml.
KNOWN_KEYS = frozenset({"type", "env", "mcp_timeout_ms"})

# The MCP client timeout applied when a datasource does not set its own.
DEFAULT_MCP_TIMEOUT_MS = 60000

# A datasource deliberately has NO read-only affordance. Upstream's
# protocol-level lock covers only Cloud SQL / AlloyDB / BigQuery, and even where
# a tool can be marked read-only (MongoDB's aggregate) that is one engine's
# shape rather than a guarantee this module can make for all of them. A
# datasource is exactly as writable as the credential behind it, and that is
# where the control belongs. These keys are rejected loudly rather than
# silently ignored, so nobody believes writes are blocked when they are not.
READ_ONLY_KEYS = frozenset({"read_only", "readOnly"})


def _fail(message: str) -> NoReturn:
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(1)


def _reject_unknown_keys(name: str, spec: dict) -> None:
    for key in sorted(set(spec) - KNOWN_KEYS):
        if key in READ_ONLY_KEYS:
            _fail(
                f"datasource '{name}': '{key}' is not supported — dev-bot does not "
                "manage read-only. A datasource is exactly as writable as the "
                "database user behind it, so scope that credential instead."
            )
        _fail(
            f"datasource '{name}': unknown key '{key}' "
            f"(known: {', '.join(sorted(KNOWN_KEYS))})"
        )


def _engine_for(name: str, spec: dict) -> dict:
    engine_type = spec.get("type")
    engine = ENGINES.get(engine_type) if isinstance(engine_type, str) else None
    if engine is None:
        # Both registries, so the error names every accepted type — a sidecar is
        # a legitimate declaration, not a typo.
        known = sorted(set(ENGINES) | set(SIDECARS))
        _fail(
            f"datasource '{name}': unknown type '{engine_type}' "
            f"(known: {', '.join(known)})"
        )
    return engine


def _validate_sidecar_env(name: str, spec: dict) -> None:
    """Every `env` key must be one the sidecar's server actually consumes.

    Engines get the same treatment from _validate_env. Without it a typo'd
    credential key is silently dropped, and the user believes it is wired.
    """
    known = set(SIDECARS[spec["type"]]["env"])
    for key in sorted(set(spec.get("env", {})) - known):
        _fail(
            f"datasource '{name}': unknown env key '{key}' for type "
            f"'{spec['type']}' (known: {', '.join(sorted(known))})"
        )


def _validate_mcp_timeout(name: str, spec: dict) -> None:
    if "mcp_timeout_ms" not in spec:
        return
    value = spec["mcp_timeout_ms"]
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0:
        _fail(
            f"datasource '{name}': 'mcp_timeout_ms' must be a positive integer "
            "(milliseconds)"
        )


def validated_items(catalogue: dict):
    """Yield (name, spec, engine) for each datasource, failing loudly on
    anything invalid. The single validation path, shared by every renderer."""
    for name in sorted(catalogue):
        spec = catalogue[name]
        _reject_unknown_keys(name, spec)
        _validate_mcp_timeout(name, spec)
        if not NAME_RE.match(name):
            _fail(f"datasource name '{name}' must match {NAME_RE.pattern}")
        if name in RESERVED_NAMES:
            _fail(
                f"datasource name '{name}' is reserved — it names the rendered "
                "compose service"
            )
        if not isinstance(spec.get("env", {}), dict):
            _fail(f"datasource '{name}': 'env' must be an object")
        if is_sidecar(spec):
            _validate_sidecar_env(name, spec)
            # Served by its own MCP server: no toolbox source, tool or toolset.
            continue
        engine = _engine_for(name, spec)
        yield name, spec, engine


def effective_env_names(catalogue: dict) -> list:
    """Every env var name the rendered tools.yaml will actually reference.

    `${VAR}` references, plus each engine's own default variable for fields the
    datasource leaves undeclared, which is what makes "export MYSQL_HOST" work.
    A literal needs no variable at all, so it contributes nothing here — the
    container is handed fewer variables, not more.
    """
    names = set()
    for _name, spec, engine in validated_items(catalogue):
        declared = spec.get("env", {})
        for field in engine["fields"]:
            _yaml_field, engine_var, default, _where, optional = field_parts(field)
            if optional and default is None and engine_var not in declared:
                continue  # omitted from the config, so nothing to pass in
            if engine_var in declared:
                ref = env_ref(declared[engine_var])
                if ref is not None:
                    names.add(ref)
            else:
                names.add(engine_var)
    return sorted(names)


def _validate_env(name, spec, engine):
    """Every `env` key must be a real field, with a scalar value."""
    database = spec.get("env", {})
    # Index 1 is the engine's variable name, whether the field is a 3-tuple
    # (source) or a 4-tuple (source/tool).
    known = {field[1] for field in engine["fields"]}

    for var, declared in database.items():
        if var not in known:
            _fail(
                f"datasource '{name}': env key '{var}' is not a {engine['type']} "
                f"field (known: {', '.join(sorted(known))})"
            )
        if declared is None or isinstance(declared, (dict, list)):
            _fail(
                f"datasource '{name}': the value for '{var}' must be a string or a "
                "number — either a literal or a ${VAR} reference to an "
                "environment variable"
            )


def _uri_query_keys(uri: str) -> set:
    """The parameter names a mongodb URI already sets."""
    _base, separator, query = uri.partition("?")
    if not separator:
        return set()
    return {part.partition("=")[0] for part in query.split("&") if part}


def _uri_has_path(uri: str) -> bool:
    """Whether the URI carries a path between its authority and its query.

    `mongodb://localhost` carries none, and the driver refuses a query string
    without one — "must have a / before the query ?" — so a `?` cannot simply be
    appended to it.
    """
    scheme_end = uri.find("://")
    start = scheme_end + 3 if scheme_end != -1 else 0
    slash = uri.find("/", start)
    query = uri.find("?", start)
    return slash != -1 and (query == -1 or slash < query)


def _uri_timeout_suffix(engine, yaml_field, uri) -> str:
    """The suffix that makes `uri` carry the engine's timeout parameters.

    Empty for any field but `uri`, for an engine that declares no params, for a
    URI it cannot read, and for one that already sets everything — an operator's
    own `serverSelectionTimeoutMS` is theirs to choose.

    The separator follows the URI it will be appended to, so a connection string
    that already has a query is not broken, and a path is inserted when there is
    none, which a query string requires.
    """
    params = engine.get("uri_timeout_params")
    if not params or yaml_field != "uri" or not isinstance(uri, str) or not uri:
        return ""
    present = _uri_query_keys(uri)
    missing = {key: value for key, value in params.items() if key not in present}
    if not missing:
        return ""
    joined = "&".join(f"{key}={value}" for key, value in missing.items())
    if "?" in uri:
        return "&" + joined
    return ("/" if not _uri_has_path(uri) else "") + "?" + joined


def _render_fields(spec, engine, where) -> list:
    """The rendered lines for the fields that belong to one document."""
    database = spec.get("env", {})
    list_fields = engine.get("list_fields", ())
    lines = []
    for field in engine["fields"]:
        yaml_field, engine_var, default, target, optional = field_parts(field)
        if target != where:
            continue

        block = False
        if engine_var in database:
            ref = env_ref(database[engine_var])
            if ref is not None:
                # The value stays out of the file: toolbox reads the variable
                # from the container's environment when it loads this config.
                # The reference itself is never rewritten; its declared default
                # is a literal we emit, so it takes the macOS rewrite like any
                # other literal.
                fallback = None
                if default is not None:
                    fallback = _default_text(yaml_field, default)
                value = (
                    f"${{{ref}:{fallback}}}" if fallback is not None else f"${{{ref}}}"
                )
                # Toolbox substitutes ${VAR} mid-string (verified against the
                # pinned image), so a suffix can ride along — but the separator
                # has to be chosen from what the URI already sets, which means
                # reading it from the environment the container will be handed.
                # The value itself is never written out.
                value += _uri_timeout_suffix(
                    engine, yaml_field, os.environ.get(ref) or default
                )
                block = yaml_field not in NUMERIC_FIELDS
            else:
                # A literal, written straight in. Non-secret values (host, port,
                # database, user) read far better inline; a secret belongs
                # behind a ${VAR} reference.
                literal = _literal_text(database[engine_var])
                literal = _macos_loopback_rewrite(yaml_field, literal)
                value = _literal_value(
                    yaml_field,
                    literal + _uri_timeout_suffix(engine, yaml_field, literal),
                )
        elif default is not None:
            # Undeclared: the engine's own variable, defaulted — exporting
            # MYSQL_HOST still works without declaring anything. The default is
            # a literal toolbox resolves inside the container, so it takes the
            # same macOS loopback rewrite a declared literal gets.
            value = f"${{{engine_var}:{_default_text(yaml_field, default)}}}"
            block = yaml_field not in NUMERIC_FIELDS
        elif optional:
            # Absent by design. Emitting ${VAR} here would turn an optional
            # field into a hard requirement the image refuses to start without.
            continue
        else:
            # Undeclared, no default: still emitted, so exporting the engine's
            # own name works. available_catalogue gates it out when unset.
            value = f"${{{engine_var}}}"
            block = yaml_field not in NUMERIC_FIELDS

        if engine_var in list_fields:
            # Upstream expects a sequence here even for one endpoint.
            lines.append(f"{yaml_field}:")
            if block:
                lines.append(f"  - {REF_BLOCK}")
                lines.append(f"    {value}")
            else:
                lines.append(f"  - {value}")
        elif block:
            lines.append(f"{yaml_field}: {REF_BLOCK}")
            lines.append(f"  {value}")
        else:
            lines.append(f"{yaml_field}: {value}")
    return lines


def _render_query_params(engine) -> list:
    """The engine's fixed `queryParams` mapping — see the note above ENGINES.

    Emitted as a mapping, never a scalar: toolbox expects a map here and
    refuses the whole config if it finds a string.
    """
    params = engine.get("query_params")
    if not params:
        return []
    lines = ["queryParams:"]
    for key, value in params.items():
        lines.append(f"  {key}: {value}")
    return lines


def render_source(name, spec, engine) -> list:
    # `env` is optional: a datasource may rely entirely on the engine's own
    # default variable names (export MYSQL_HOST and declare nothing).
    lines = ["kind: source", f"name: {name}", f"type: {engine['type']}"]
    return lines + _render_fields(spec, engine, "source") + _render_query_params(engine)


def render_tool(name, spec, engine) -> list:
    tool = engine["tool"]
    lines = [
        "kind: tool",
        f"name: {name}_{tool['name']}",
        f"type: {tool['type']}",
        f"source: {name}",
        f"description: {tool['description']}",
    ]
    return lines + _render_fields(spec, engine, "tool") + list(engine.get("tool_body", []))


def render(catalogue):
    if not isinstance(catalogue, dict):
        _fail("catalogue must be an object of datasource name -> definition")

    docs = []
    for name, spec, engine in validated_items(catalogue):
        _validate_env(name, spec, engine)
        tool_name = f"{name}_{engine['tool']['name']}"

        docs.append("\n".join(render_source(name, spec, engine)))
        docs.append("\n".join(render_tool(name, spec, engine)))
        docs.append("\n".join(["kind: toolset", f"name: {name}", "tools:", f"- {tool_name}"]))

    if not docs:
        return "# No datasources configured in .devbot.global.jsonc.\n"
    return "\n---\n".join(docs) + "\n"


def load_catalogue(raw: str) -> dict:
    """Parse a catalogue from JSON text, failing loudly on anything unusable."""
    if not raw.strip():
        _fail("no catalogue on stdin")
    try:
        catalogue = json.loads(raw)
    except json.JSONDecodeError as exc:
        _fail(f"catalogue is not valid JSON: {exc}")
    if catalogue is None:
        return {}
    if not isinstance(catalogue, dict):
        _fail("catalogue must be an object of datasource name -> definition")
    return catalogue


def main():
    catalogue = load_catalogue(sys.stdin.read())

    # `--env-names` prints just the env var name set, for the compose renderer.
    if "--env-names" in sys.argv[1:]:
        sys.stdout.write(json.dumps(effective_env_names(catalogue)) + "\n")
    # `--toolbox-names` prints the toolbox-backed names, for callers counting
    # what the gateway can serve at all. A sidecar never appears in tools.yaml,
    # so counting the raw catalogue reports every sidecar as a dropped source.
    elif "--toolbox-names" in sys.argv[1:]:
        names = [
            n for n, spec in catalogue.items()
            if not (isinstance(spec, dict) and is_sidecar(spec))
        ]
        sys.stdout.write(" ".join(names) + "\n")
    # `--mcp-timeouts` prints each datasource's MCP client timeout in
    # milliseconds, defaulting to DEFAULT_MCP_TIMEOUT_MS, for init.sh's harness
    # manifests. validated_items runs first so an unusable value fails here —
    # naming the datasource — instead of reaching a manifest.
    elif "--mcp-timeouts" in sys.argv[1:]:
        list(validated_items(catalogue))
        timeouts = {
            name: spec.get("mcp_timeout_ms", DEFAULT_MCP_TIMEOUT_MS)
            for name, spec in catalogue.items()
            if isinstance(spec, dict)
        }
        sys.stdout.write(json.dumps(timeouts) + "\n")
    else:
        sys.stdout.write(render(catalogue))


if __name__ == "__main__":
    main()
