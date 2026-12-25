import gleam/dynamic/decode
import gleam/http
import gleam/http/request
import gleam/json
import gleam/option.{None, Some}
import gleeunit/should
import gloq
import gloq/response
import gloq/responses
import gloq/tools

fn assert_json(actual: String, expected: String) {
  let assert Ok(actual) = json.parse(actual, decode.dynamic)
  let assert Ok(expected) = json.parse(expected, decode.dynamic)
  actual |> should.equal(expected)
}

fn weather_tool() -> tools.FunctionTool {
  tools.FunctionTool(
    name: "weather",
    description: "Get weather",
    parameters: json.object([
      #("type", json.string("object")),
      #("properties", json.object([])),
      #("required", json.array([], json.string)),
      #("additionalProperties", json.bool(False)),
    ]),
    strict: True,
  )
}

pub fn chat_tool_definition_test() {
  let req =
    gloq.new_groq_request()
    |> gloq.with_model("openai/gpt-oss-20b")
    |> gloq.with_tools([weather_tool()])
    |> gloq.with_tool_choice(tools.NamedFunction("weather"))
    |> gloq.with_max_completion_tokens(128)
    |> gloq.with_reasoning_effort("low")
    |> gloq.build()
  assert_json(
    req.body,
    "{
    \"model\": \"openai/gpt-oss-20b\",
    \"messages\": [{\"role\": \"\", \"content\": \"\"}],
    \"tools\": [{\"type\": \"function\", \"function\": {
      \"name\": \"weather\", \"description\": \"Get weather\",
      \"parameters\": {\"type\": \"object\", \"properties\": {},
        \"required\": [], \"additionalProperties\": false}, \"strict\": true}}],
    \"tool_choice\": {\"type\": \"function\", \"function\": {\"name\": \"weather\"}},
    \"max_completion_tokens\": 128, \"reasoning_effort\": \"low\"
  }",
  )
}

pub fn chat_tool_choices_test() {
  tools.choice_to_json(tools.Auto) |> json.to_string |> assert_json("\"auto\"")
  tools.choice_to_json(tools.NoTools)
  |> json.to_string
  |> assert_json("\"none\"")
  tools.choice_to_json(tools.Required)
  |> json.to_string
  |> assert_json("\"required\"")
}

pub fn tool_conversation_round_trip_test() {
  let assert Ok(completion) = response.decode(tool_completion)
  response.content(completion) |> should.equal("")
  response.tool_calls(completion)
  |> should.equal([tools.ToolCall("call_1", "weather", "{}")])
  let req =
    gloq.new_groq_request()
    |> gloq.with_model("openai/gpt-oss-20b")
    |> gloq.add_user_message("Weather?")
    |> gloq.add_tool_calls(None, response.tool_calls(completion))
    |> gloq.add_tool_result("call_1", "Sunny")
    |> gloq.build()
  assert_json(
    req.body,
    "{
    \"model\": \"openai/gpt-oss-20b\", \"messages\": [
      {\"role\": \"user\", \"content\": \"Weather?\"},
      {\"role\": \"assistant\", \"content\": null, \"tool_calls\": [
        {\"id\": \"call_1\", \"type\": \"function\", \"function\": {
          \"name\": \"weather\", \"arguments\": \"{}\"}}]},
      {\"role\": \"tool\", \"tool_call_id\": \"call_1\", \"content\": \"Sunny\"}
    ]
  }",
  )
}

pub fn assistant_tool_calls_with_text_test() {
  let req =
    gloq.new_groq_request()
    |> gloq.with_messages([gloq.AssistantToolCalls(Some("Checking"), [])])
    |> gloq.build()
  assert_json(
    req.body,
    "{\"model\": \"\", \"messages\": [
    {\"role\": \"assistant\", \"content\": \"Checking\", \"tool_calls\": []}]}",
  )
}

pub fn legacy_token_setter_uses_current_wire_field_test() {
  let req = gloq.new_groq_request() |> gloq.with_max_tokens(64) |> gloq.build()
  assert_json(
    req.body,
    "{\"model\": \"\", \"messages\": [
    {\"role\": \"\", \"content\": \"\"}], \"max_completion_tokens\": 64}",
  )
}

pub fn structured_output_test() {
  let req =
    gloq.new_groq_request()
    |> gloq.with_response_format("json_object")
    |> gloq.with_json_schema("answer", weather_tool().parameters, True)
    |> gloq.build()
  assert_json(
    req.body,
    "{\"model\": \"\", \"messages\": [
    {\"role\": \"\", \"content\": \"\"}], \"response_format\": {
    \"type\": \"json_schema\", \"json_schema\": {\"name\": \"answer\", \"strict\": true,
      \"schema\": {\"type\": \"object\", \"properties\": {},
        \"required\": [], \"additionalProperties\": false}}}}",
  )
}

pub fn response_format_last_setter_wins_test() {
  let req =
    gloq.new_groq_request()
    |> gloq.with_json_schema("answer", json.object([]), True)
    |> gloq.with_response_format("json_object")
    |> gloq.build()
  assert_json(
    req.body,
    "{\"model\": \"\", \"messages\": [
    {\"role\": \"\", \"content\": \"\"}],
    \"response_format\": {\"type\": \"json_object\"}}",
  )
}

const tool_completion = "{
  \"id\": \"chat_1\", \"model\": \"openai/gpt-oss-20b\",
  \"choices\": [{\"index\": 0, \"finish_reason\": \"tool_calls\", \"message\": {
    \"role\": \"assistant\", \"content\": null, \"tool_calls\": [{
      \"id\": \"call_1\", \"type\": \"function\",
      \"function\": {\"name\": \"weather\", \"arguments\": \"{}\"}}]}}],
  \"usage\": {\"prompt_tokens\": 10, \"completion_tokens\": 5, \"total_tokens\": 15}
}"

pub fn text_completion_compatibility_test() {
  let assert Ok(completion) =
    response.decode(
      "{
    \"id\": \"c\", \"model\": \"m\", \"choices\": [{\"index\": 0,
      \"finish_reason\": \"stop\", \"message\": {\"role\": \"assistant\", \"content\": \"Hello\"}}],
    \"usage\": {\"prompt_tokens\": 1, \"completion_tokens\": 1, \"total_tokens\": 2}}",
    )
  response.content(completion) |> should.equal("Hello")
  response.all_contents(completion) |> should.equal(["Hello"])
  response.tool_calls(completion) |> should.equal([])
  completion.usage.total_tokens |> should.equal(2)
}

pub fn missing_content_in_tool_message_test() {
  let assert Ok(completion) =
    response.decode(
      "{
    \"id\": \"c\", \"model\": \"m\", \"choices\": [{\"index\": 0,
      \"finish_reason\": \"tool_calls\", \"message\": {\"role\": \"assistant\", \"tool_calls\": [
        {\"id\": \"c\", \"type\": \"function\", \"function\": {\"name\": \"weather\", \"arguments\": \"{}\"}}]}}],
    \"usage\": {\"prompt_tokens\": 1, \"completion_tokens\": 1, \"total_tokens\": 2}}",
    )
  response.content(completion) |> should.equal("")
}

pub fn malformed_content_is_rejected_test() {
  response.decode(
    "{
    \"id\": \"c\", \"model\": \"m\", \"choices\": [{\"index\": 0,
      \"finish_reason\": null, \"message\": {\"role\": \"assistant\", \"content\": 42}}],
    \"usage\": {\"prompt_tokens\": 1, \"completion_tokens\": 1, \"total_tokens\": 2}}",
  )
  |> should.be_error()
}

pub fn malformed_tool_arguments_are_rejected_test() {
  json.parse(
    "{\"id\": \"c\", \"type\": \"function\", \"function\": {
    \"name\": \"weather\", \"arguments\": {}}}",
    tools.call_decoder(),
  )
  |> should.be_error()
  json.parse(
    "{\"id\": \"c\", \"type\": \"unknown\", \"function\": {
    \"name\": \"weather\", \"arguments\": \"{}\"}}",
    tools.call_decoder(),
  )
  |> should.be_error()
}

pub fn api_error_optional_code_test() {
  response.decode_error(
    "{\"error\": {\"message\": \"Unauthorized\", \"type\": \"auth\"}}",
  )
  |> should.equal(Ok(response.ApiError("Unauthorized", "auth", None)))
  response.decode_error(
    "{\"error\": {\"message\": \"Rate limited\", \"type\": \"limit\", \"code\": null}}",
  )
  |> should.equal(Ok(response.ApiError("Rate limited", "limit", None)))
  response.decode_error(
    "{\"error\": {\"message\": \"Bad\", \"type\": \"request\", \"code\": \"invalid\"}}",
  )
  |> should.equal(Ok(response.ApiError("Bad", "request", Some("invalid"))))
}

pub fn invalid_chat_json_test() {
  response.decode("invalid") |> should.be_error()
  response.decode("{}") |> should.be_error()
  response.decode_error("{}") |> should.be_error()
}

pub fn missing_text_without_calls_is_rejected_test() {
  response.decode(
    "{
    \"id\": \"c\", \"model\": \"m\", \"choices\": [{\"index\": 0,
      \"finish_reason\": \"stop\", \"message\": {\"role\": \"assistant\"}}],
    \"usage\": {\"prompt_tokens\": 1, \"completion_tokens\": 1, \"total_tokens\": 2}}",
  )
  |> should.be_error()
}

pub fn responses_request_test() {
  let req =
    responses.new("test-key", "openai/gpt-oss-20b", "Hello\n\"World\"")
    |> responses.with_instructions("Be concise")
    |> responses.with_max_output_tokens(256)
    |> responses.build()
  req.method |> should.equal(http.Post)
  req.scheme |> should.equal(http.Https)
  req.host |> should.equal("api.groq.com")
  req.path |> should.equal("/openai/v1/responses")
  request.get_header(req, "authorization")
  |> should.equal(Ok("Bearer test-key"))
  request.get_header(req, "content-type")
  |> should.equal(Ok("application/json"))
  assert_json(
    req.body,
    "{\"model\": \"openai/gpt-oss-20b\", \"input\": \"Hello\\n\\\"World\\\"\",
    \"instructions\": \"Be concise\", \"max_output_tokens\": 256,
    \"tools\": [], \"store\": false, \"stream\": false}",
  )
}

pub fn responses_function_format_test() {
  let req =
    responses.new("k", "m", "Hi")
    |> responses.with_tools([responses.Function(weather_tool())])
    |> responses.build()
  assert_json(
    req.body,
    "{\"model\": \"m\", \"input\": \"Hi\",
    \"tools\": [{\"type\": \"function\", \"name\": \"weather\", \"description\": \"Get weather\",
      \"parameters\": {\"type\": \"object\", \"properties\": {},
        \"required\": [], \"additionalProperties\": false}, \"strict\": true}],
    \"store\": false, \"stream\": false}",
  )
}

pub fn remote_mcp_approval_and_allowlist_test() {
  let server =
    responses.McpServer(
      "docs",
      "https://example.com/mcp",
      [#("Authorization", "Bearer test-token")],
      Some(["search"]),
      responses.Always,
    )
  let req =
    responses.new("k", "m", "Find docs")
    |> responses.with_tools([responses.Mcp(server)])
    |> responses.build()
  assert_json(
    req.body,
    "{\"model\": \"m\", \"input\": \"Find docs\", \"tools\": [{
    \"type\": \"mcp\", \"server_label\": \"docs\", \"server_url\": \"https://example.com/mcp\",
    \"headers\": {\"Authorization\": \"Bearer test-token\"},
    \"allowed_tools\": [\"search\"], \"require_approval\": \"always\"}],
    \"store\": false, \"stream\": false}",
  )
}

pub fn mcp_all_tools_and_empty_allowlist_differ_test() {
  let server =
    responses.McpServer(
      "docs",
      "https://example.com/mcp",
      [],
      None,
      responses.Never,
    )
  let all =
    responses.new("k", "m", "Hi")
    |> responses.with_tools([responses.Mcp(server)])
    |> responses.build()
  assert_json(
    all.body,
    "{\"model\": \"m\", \"input\": \"Hi\", \"tools\": [{
    \"type\": \"mcp\", \"server_label\": \"docs\", \"server_url\": \"https://example.com/mcp\",
    \"headers\": {}, \"require_approval\": \"never\"}], \"store\": false, \"stream\": false}",
  )
  let none =
    responses.new("k", "m", "Hi")
    |> responses.with_tools([
      responses.Mcp(responses.McpServer(..server, allowed_tools: Some([]))),
    ])
    |> responses.build()
  let decoder = {
    use tools <- decode.field(
      "tools",
      decode.list({
        use names <- decode.field("allowed_tools", decode.list(decode.string))
        decode.success(names)
      }),
    )
    decode.success(tools)
  }
  json.parse(none.body, decoder) |> should.equal(Ok([[]]))
}

pub fn responses_history_input_test() {
  let req =
    responses.new("k", "m", "ignored")
    |> responses.with_input(
      json.array(
        [
          json.object([
            #("role", json.string("user")),
            #("content", json.string("Hi")),
          ]),
          json.object([
            #("type", json.string("function_call_output")),
            #("call_id", json.string("call_1")),
            #("output", json.string("Sunny")),
          ]),
        ],
        fn(item) { item },
      ),
    )
    |> responses.build()
  assert_json(
    req.body,
    "{\"model\": \"m\", \"input\": [
    {\"role\": \"user\", \"content\": \"Hi\"},
    {\"type\": \"function_call_output\", \"call_id\": \"call_1\", \"output\": \"Sunny\"}],
    \"tools\": [], \"store\": false, \"stream\": false}",
  )
}

pub fn responses_output_text_and_events_test() {
  let assert Ok(res) =
    responses.decode(
      "{
    \"id\": \"r\", \"model\": \"m\", \"status\": \"completed\", \"output\": [
      {\"type\": \"mcp_call\", \"name\": \"search\", \"output\": \"data\"},
      {\"type\": \"message\", \"role\": \"assistant\", \"content\": [
        {\"type\": \"output_text\", \"text\": \"Hello\"},
        {\"type\": \"refusal\", \"refusal\": \"No\"},
        {\"type\": \"output_text\", \"text\": \" world\"}]},
      {\"type\": \"future_event\", \"new_field\": 42},
      {\"type\": \"message\", \"role\": \"assistant\", \"content\": [
        {\"type\": \"output_text\", \"text\": \"!\"}]}]}",
    )
  responses.output_text(res) |> should.equal("Hello world!")
  let assert [mcp, _, unknown, _] = res.output
  mcp.kind |> should.equal("mcp_call")
  let decoder = {
    use value <- decode.field("new_field", decode.int)
    decode.success(value)
  }
  decode.run(unknown.data, decoder) |> should.equal(Ok(42))
}

pub fn empty_responses_output_test() {
  let assert Ok(res) =
    responses.decode(
      "{
    \"id\": \"r\", \"model\": \"m\", \"status\": \"incomplete\", \"output\": []}",
    )
  res.status |> should.equal("incomplete")
  responses.output_text(res) |> should.equal("")
}

pub fn invalid_responses_json_test() {
  responses.decode("invalid") |> should.be_error()
  responses.decode("{}") |> should.be_error()
  responses.decode(
    "{\"id\": \"r\", \"model\": \"m\", \"status\": \"completed\", \"output\": [{}]}",
  )
  |> should.be_error()
  responses.decode(
    "{\"id\": \"r\", \"model\": \"m\", \"status\": \"completed\", \"output\": [
    {\"type\": \"message\", \"role\": \"assistant\", \"content\": [{\"type\": \"output_text\", \"text\": 42}]}]}",
  )
  |> should.be_error()
}
