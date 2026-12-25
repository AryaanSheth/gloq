/// Types shared by chat completions and the Responses API.
import gleam/dynamic/decode
import gleam/json.{type Json}

/// A local function exposed to the model. Parameters are a JSON Schema object.
pub type FunctionTool {
  FunctionTool(
    name: String,
    description: String,
    parameters: Json,
    strict: Bool,
  )
}

/// Controls whether the model may call functions.
pub type ToolChoice {
  Auto
  NoTools
  Required
  NamedFunction(String)
}

/// Arguments remain a JSON string. Decode and validate them before execution.
pub type ToolCall {
  ToolCall(id: String, name: String, arguments: String)
}

/// Encodes the chat-completions function tool format.
pub fn to_json(tool: FunctionTool) -> Json {
  json.object([
    #("type", json.string("function")),
    #(
      "function",
      json.object([
        #("name", json.string(tool.name)),
        #("description", json.string(tool.description)),
        #("parameters", tool.parameters),
        #("strict", json.bool(tool.strict)),
      ]),
    ),
  ])
}

/// Encodes the chat-completions tool choice format.
pub fn choice_to_json(choice: ToolChoice) -> Json {
  case choice {
    Auto -> json.string("auto")
    NoTools -> json.string("none")
    Required -> json.string("required")
    NamedFunction(name) ->
      json.object([
        #("type", json.string("function")),
        #("function", json.object([#("name", json.string(name))])),
      ])
  }
}

/// Encodes a function call for an assistant message in chat history.
pub fn call_to_json(call: ToolCall) -> Json {
  json.object([
    #("id", json.string(call.id)),
    #("type", json.string("function")),
    #(
      "function",
      json.object([
        #("name", json.string(call.name)),
        #("arguments", json.string(call.arguments)),
      ]),
    ),
  ])
}

/// Decodes a chat-completions function call.
pub fn call_decoder() -> decode.Decoder(ToolCall) {
  use id <- decode.field("id", decode.string)
  use kind <- decode.field("type", decode.string)
  use function <- decode.field("function", {
    use name <- decode.field("name", decode.string)
    use arguments <- decode.field("arguments", decode.string)
    decode.success(#(name, arguments))
  })
  let call = ToolCall(id, function.0, function.1)
  case kind {
    "function" -> decode.success(call)
    _ -> decode.failure(call, "function tool call")
  }
}
