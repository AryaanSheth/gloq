# gloq

[![Package Version](https://img.shields.io/hexpm/v/gloq)](https://hex.pm/packages/gloq)
[![Hex Docs](https://img.shields.io/badge/hex-docs-ffaff3)](https://hexdocs.pm/gloq/)
[![test](https://github.com/AryaanSheth/gloq/actions/workflows/test.yml/badge.svg)](https://github.com/AryaanSheth/gloq/actions/workflows/test.yml)

A Gleam library for [GroqCloud](https://console.groq.com/docs). Build chat
completion and Responses API requests, then send them with your HTTP client.
Supports function calling, JSON Schema output, and remote MCP through Groq.

Requires Gleam 1.16 or newer. Erlang requires OTP 27 or newer for `gleam_json`.
Builders and decoders also run on JavaScript. Only the legacy `gloq.send`
function requires Erlang.

```sh
gleam add gloq
```

## Send a chat request

This Erlang example uses the included Hackney bindings. Supply your key from
your application's configuration.

```gleam
import gleam/hackney
import gleam/io
import gloq
import gloq/response

@target(erlang)
pub fn chat(api_key: String) {
  let req =
    gloq.default_groq_request()
    |> gloq.with_key(api_key)
    |> gloq.with_context("What is Gleam?")
    |> gloq.with_max_completion_tokens(256)
    |> gloq.build()

  let assert Ok(res) = hackney.send(req)
  case res.status {
    200 -> {
      let assert Ok(completion) = response.decode(res.body)
      io.println(response.content(completion))
    }
    _ -> {
      let assert Ok(error) = response.decode_error(res.body)
      io.println(error.message)
    }
  }
}
```

On JavaScript, pass the same `Request(String)` to a compatible HTTP client.
Check the HTTP status before decoding successful responses. The library does
not retry requests or execute tools.

## Build a conversation

```gleam
import gloq
import gloq/models

pub fn conversation(api_key: String) {
  gloq.default_groq_request()
  |> gloq.with_key(api_key)
  |> gloq.with_model(models.llama_3_3_70b_versatile)
  |> gloq.with_system_prompt("Reply in one sentence.")
  |> gloq.add_user_message("What is Gleam?")
  |> gloq.add_assistant_message("A typed language for Erlang and JavaScript.")
  |> gloq.add_user_message("What is its mascot?")
  |> gloq.build()
}
```

When `messages` is nonempty, it replaces the single-turn `user` and `context`
fields. A configured system prompt is prepended to either form.

## Call a local function

Define functions with JSON Schema parameters. Decode the response, validate
the arguments, execute the function in your application, and send its result
with the original call ID.

```gleam
import gleam/json
import gleam/option.{None}
import gloq
import gloq/models
import gloq/response
import gloq/tools

pub fn weather_request(api_key: String) {
  let weather = tools.FunctionTool(
    name: "weather",
    description: "Get the current local weather",
    parameters: json.object([
      #("type", json.string("object")),
      #("properties", json.object([])),
      #("required", json.array([], json.string)),
      #("additionalProperties", json.bool(False)),
    ]),
    strict: True,
  )

  gloq.default_groq_request()
  |> gloq.with_key(api_key)
  |> gloq.with_model(models.gpt_oss_20b)
  |> gloq.add_user_message("What is the local weather?")
  |> gloq.with_tools([weather])
  |> gloq.with_tool_choice(tools.Required)
}

pub fn weather_result(builder: gloq.GroqRequestBuilder, body: String) {
  let assert Ok(completion) = response.decode(body)
  let calls = response.tool_calls(completion)
  let assert [call] = calls
  builder
  |> gloq.add_tool_calls(None, calls)
  |> gloq.add_tool_result(call.id, "Sunny, 20 C")
  |> gloq.with_tool_choice(tools.Auto)
  |> gloq.build()
}
```

Tool arguments remain JSON strings. The library never executes model-supplied
function names. Preserve all calls and append one result for each ID when
parallel calling is enabled. Tool-only assistant messages may have null or
omitted content. `response.content` exposes that content as an empty string.

## Request structured output

Use `with_json_schema(builder, name, schema, strict)` on a model that supports
[structured outputs](https://console.groq.com/docs/structured-outputs). Schemas
are `gleam/json.Json` values. Strict schemas require every property to be
required and `additionalProperties` to be false.

`with_response_format("json_object")` remains available for JSON object mode.
In that mode, instruct the model to return JSON. The most recent format setter
replaces the previous format. Check Groq's model restrictions before combining
structured output, tools, and streaming.

## Use the Responses API and remote MCP

Groq's [Responses API](https://console.groq.com/docs/responses-api) and
[remote MCP](https://console.groq.com/docs/tool-use/remote-mcp) are beta APIs.
Responses tools use a different format from chat tools. The `gloq/responses`
module encodes that format separately.

```gleam
import gleam/option.{Some}
import gloq/models
import gloq/responses

pub fn search_docs(api_key: String) {
  let server = responses.McpServer(
    label: "docs",
    url: "https://your-trusted-server.example/mcp",
    headers: [],
    allowed_tools: Some(["search"]),
    approval: responses.Always,
  )

  responses.new(api_key, models.gpt_oss_20b, "Find the installation guide")
  |> responses.with_instructions("Use the documentation server.")
  |> responses.with_tools([responses.Mcp(server)])
  |> responses.with_max_output_tokens(1024)
  |> responses.build()
}
```

After sending the request, call `responses.decode(res.body)`. Check its `status`
and read `responses.output_text(decoded)` for assistant text. Every output item
retains its `kind` and full `data` as `gleam/dynamic.Dynamic`. Decode `data` with
`gleam/dynamic/decode` to handle function calls, MCP results, approval requests,
or future output types. Malformed known text messages fail decoding.

`Always` requests approval events. Your application must handle these events
before continuing. `Never` permits Groq to execute the allowed tools without an
approval event. `allowed_tools: None` permits every server tool; `Some([])`
permits none. Connect only to trusted servers because they can receive your
request context. Pass server credentials in `headers`.

Requests are non-streaming and stateless. Use `responses.with_input` with a JSON
array to supply conversation history, prior output items, function results,
or `mcp_approval_response` items. Retain their IDs. The module configures Groq's
hosted MCP client; it does not implement a standalone MCP transport or A2A.

## Reference

See [HexDocs](https://hexdocs.pm/gloq/) for all builder functions and types.

| Function | Purpose |
|---|---|
| `default_groq_request` | Chat builder with the `llama-3.1-8b-instant` model |
| `new_groq_request` | Chat builder with optional fields omitted |
| `with_model` | Any Groq model ID, including newly released models |
| `with_max_completion_tokens` | Output limit including reasoning tokens |
| `with_max_tokens` | Alias that emits `max_completion_tokens` |
| `with_reasoning_effort` | Model-specific effort string |
| `with_tools` | Function definitions for chat |
| `with_tool_choice` | `Auto`, `NoTools`, `Required`, or `NamedFunction` |
| `with_json_schema` | Named JSON Schema output |
| `with_stream` | Request SSE from chat; your HTTP client must parse events |
| `list_models` | Request the live model catalog |
| `get_model` | Request details for a model ID |

Current production model constants include `llama_3_1_8b_instant`,
`llama_3_3_70b_versatile`, `gpt_oss_20b`, and `gpt_oss_120b`. Historical constants
remain for source compatibility and do not imply that a model is available.
Use the [live model catalog](https://console.groq.com/docs/models) or
`gloq.list_models(api_key)` to check availability.

## Upgrade and verify

See [CHANGELOG.md](CHANGELOG.md) for the breaking type changes in 3.0.0.

```sh
gleam deps download
gleam test
gleam test --target javascript
gleam format --check src test
gleam docs build
gleam export hex-tarball
```

On PowerShell, `./scripts/check-release.ps1` runs these release checks.
Use `-Gleam path/to/gleam.exe` to select a compiler.
Use `-Target javascript` to check README examples, tests, and docs on JavaScript
without Erlang or Hex tarball export. Use `-Target erlang` for Erlang checks and
Hex tarball export. The default `-Target all` checks both targets and exports
the tarball. Full release verification requires OTP 27 or newer.
