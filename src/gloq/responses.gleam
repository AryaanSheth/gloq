/// Groq's beta Responses API, including remote MCP tool configuration.
/// Requests are built locally. Your HTTP client performs the network operation.
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/http
import gleam/http/request.{type Request}
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gloq/tools.{type FunctionTool}

/// Approval policy is explicit. Always asks Groq for approval requests.
pub type Approval {
  Always
  Never
}

/// A remote MCP server accessed by Groq, not by this library.
/// None for allowed_tools permits all tools. Some([]) permits none.
pub type McpServer {
  McpServer(
    label: String,
    url: String,
    headers: List(#(String, String)),
    allowed_tools: Option(List(String)),
    approval: Approval,
  )
}

/// Responses functions have a flat wire format distinct from chat tools.
pub type Tool {
  Function(FunctionTool)
  Mcp(McpServer)
}

/// Input may be a JSON string or a JSON array of conversation/output items.
pub type Builder {
  Builder(
    key: String,
    model: String,
    input: Json,
    instructions: Option(String),
    tools: List(Tool),
    max_output_tokens: Option(Int),
  )
}

/// Creates a request with string input and no optional parameters.
pub fn new(key: String, model: String, input: String) -> Builder {
  Builder(key, model, json.string(input), None, [], None)
}

/// Replaces input with a JSON string or array for stateless conversation history.
/// Retain prior output items and append function results when continuing a turn.
pub fn with_input(builder: Builder, input: Json) -> Builder {
  Builder(..builder, input: input)
}

/// Sets system instructions for this request.
pub fn with_instructions(builder: Builder, instructions: String) -> Builder {
  Builder(..builder, instructions: Some(instructions))
}

/// Replaces all function and remote MCP tool definitions.
pub fn with_tools(builder: Builder, tools: List(Tool)) -> Builder {
  Builder(..builder, tools: tools)
}

/// Sets the output token budget, including reasoning tokens.
pub fn with_max_output_tokens(builder: Builder, limit: Int) -> Builder {
  Builder(..builder, max_output_tokens: Some(limit))
}

fn tool_to_json(tool: Tool) -> Json {
  case tool {
    Function(tool) ->
      json.object([
        #("type", json.string("function")),
        #("name", json.string(tool.name)),
        #("description", json.string(tool.description)),
        #("parameters", tool.parameters),
        #("strict", json.bool(tool.strict)),
      ])
    Mcp(server) -> {
      let fields = [
        #("type", json.string("mcp")),
        #("server_label", json.string(server.label)),
        #("server_url", json.string(server.url)),
        #(
          "headers",
          json.object(
            list.map(server.headers, fn(header) {
              #(header.0, json.string(header.1))
            }),
          ),
        ),
        #(
          "require_approval",
          json.string(case server.approval {
            Always -> "always"
            Never -> "never"
          }),
        ),
      ]
      let fields = case server.allowed_tools {
        None -> fields
        Some(names) ->
          list.append(fields, [
            #("allowed_tools", json.array(names, json.string)),
          ])
      }
      json.object(fields)
    }
  }
}

/// Builds a non-streaming Responses request. Groq maintains no server-side history.
pub fn build(builder: Builder) -> Request(String) {
  let fields = [
    #("model", json.string(builder.model)),
    #("input", builder.input),
    #("tools", json.array(builder.tools, tool_to_json)),
    #("store", json.bool(False)),
    #("stream", json.bool(False)),
  ]
  let fields = case builder.instructions {
    None -> fields
    Some(text) -> list.append(fields, [#("instructions", json.string(text))])
  }
  let fields = case builder.max_output_tokens {
    None -> fields
    Some(limit) ->
      list.append(fields, [#("max_output_tokens", json.int(limit))])
  }
  request.new()
  |> request.set_method(http.Post)
  |> request.set_host("api.groq.com")
  |> request.set_path("/openai/v1/responses")
  |> request.set_header("Authorization", "Bearer " <> builder.key)
  |> request.set_header("Content-Type", "application/json")
  |> request.set_body(json.to_string(json.object(fields)))
}

/// Output items retain their complete payload, including unknown future types.
pub type Output {
  Output(kind: String, data: Dynamic)
}

/// Responses can be completed, incomplete, or failed. Check status before use.
/// Decode output item data with gleam/dynamic/decode to handle MCP events.
pub type Response {
  Response(id: String, model: String, status: String, output: List(Output))
}

fn output_decoder() -> decode.Decoder(Output) {
  use kind <- decode.field("type", decode.string)
  use data <- decode.then(decode.dynamic)
  case kind {
    "message" -> {
      use _ <- decode.then(message_text_decoder())
      decode.success(Output(kind, data))
    }
    _ -> decode.success(Output(kind, data))
  }
}

fn response_decoder() -> decode.Decoder(Response) {
  use id <- decode.field("id", decode.string)
  use model <- decode.field("model", decode.string)
  use status <- decode.field("status", decode.string)
  use output <- decode.field("output", decode.list(output_decoder()))
  decode.success(Response(id, model, status, output))
}

/// Decodes a non-streaming Responses API envelope without discarding tool events.
pub fn decode(body: String) -> Result(Response, json.DecodeError) {
  json.parse(body, response_decoder())
}

fn text_decoder() -> decode.Decoder(String) {
  use kind <- decode.field("type", decode.string)
  case kind {
    "output_text" -> decode.field("text", decode.string, decode.success)
    _ -> decode.success("")
  }
}

fn message_text_decoder() -> decode.Decoder(String) {
  use role <- decode.field("role", decode.string)
  use content <- decode.field("content", decode.list(text_decoder()))
  decode.success(case role {
    "assistant" -> string.join(content, "")
    _ -> ""
  })
}

/// Concatenates output_text parts from assistant messages in output order.
/// Tool events, refusals, and other output kinds remain available in output.
pub fn output_text(response: Response) -> String {
  response.output
  |> list.filter_map(fn(item) {
    case item.kind {
      "message" -> {
        decode.run(item.data, message_text_decoder())
        |> result.replace_error(Nil)
      }
      _ -> Error(Nil)
    }
  })
  |> string.join("")
}
