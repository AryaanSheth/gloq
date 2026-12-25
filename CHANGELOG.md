# Changelog

## 3.0.0

- Support Gleam 1.16 and newer, with CI for 1.16.0 and 1.19.2.
- Support JavaScript request builders and decoders. The legacy Hackney `send`
  function is available only on Erlang.
- Add typed function definitions, tool choices, assistant tool calls, and tool
  results for chat completions.
- Decode null or omitted content in tool-call messages and preserve function calls.
- Add `with_json_schema` for structured outputs and `with_reasoning_effort`.
- Add `with_max_completion_tokens`. Both token limit setters now emit
  `max_completion_tokens` instead of the deprecated `max_tokens` field.
- Add `gloq/responses` for the beta Responses API, including function definitions,
  remote MCP servers, explicit approval policies, and tool allowlists.
- Preserve Responses output items, including unknown types, for caller decoding.
- Accept API errors that omit the optional `code` field.
- Add current production model constants and label historical IDs as retired.

### Migration from 2.x

Use the builder functions to construct `GroqRequestBuilder`. Its record has new
fields for tools, tool choice, reasoning effort, and JSON Schema output.

`Message` has new `AssistantToolCalls` and `ToolResult` variants. Update exhaustive
matches. Existing `Message(role, content)` construction remains valid.

`ResponseMessage` has a new `tool_calls` field. For tool-call messages, null or
absent content is exposed as an empty string. Use `response.tool_calls` to retrieve
calls. Messages without text or function calls fail decoding.

The minimum supported compiler is now Gleam 1.16.0. Erlang users need OTP 27 or
newer because `gleam_json` uses OTP's JSON module.
