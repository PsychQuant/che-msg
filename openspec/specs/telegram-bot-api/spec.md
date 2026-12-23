# telegram-bot-api Specification

## Purpose

Defines how `che-telegram-bot-mcp` exchanges JSON with the Telegram Bot API and with its callers: the `TelegramBotAPI` library that sends the requests, and the answers that the MCP server and the `telegram-bot` command give from it.

## Requirements

### Requirement: Values that are not valid JSON are reported as errors

Before it writes a value as JSON, the package SHALL check that the value is one JSON can hold. A number that is not finite, or a type JSON has no form for, SHALL be reported as a `TelegramError` that the caller can catch, and the process SHALL keep running. This applies to the body of a Bot API request, to the answer of an MCP tool and to the output of the `telegram-bot` command. The error for a request SHALL name the Bot API method and say that the request was not sent, and no HTTP request SHALL be made. The error for an answer SHALL say that Telegram carried out the call and that repeating it repeats its effect, because the caller of a sending tool otherwise sends the message a second time.

#### Scenario: Request parameter that JSON cannot hold

- **WHEN** a caller of `TelegramBotAPI` passes a parameter that is not valid JSON
- **THEN** the call throws an error that names the method and says the request was not sent
- **AND** no HTTP request is made

##### Example: coordinates that are not finite, and a date as the chat id

| Call | Error |
| ---- | ----- |
| `sendLocation(chatId: "1", latitude: NaN, longitude: 121)` | `The sendLocation request was not sent: a parameter has a value JSON cannot hold (a number that is not finite, or an unsupported type)` |
| `sendLocation(chatId: "1", latitude: 25, longitude: infinity)` | the same |
| `getChat(chatId: Date())` | the same, with `getChat` |

##### Example: a call after a refused one

- **GIVEN** `sendLocation(chatId: "1", latitude: NaN, longitude: 121)` was refused
- **WHEN** `sendLocation(chatId: "1", latitude: 25, longitude: 121.5)` is called
- **THEN** one HTTP request is made, with the body `{"chat_id":"1","latitude":25,"longitude":121.5}`, and its answer is returned

#### Scenario: Answer that JSON cannot hold

- **WHEN** the answer of a Bot API call holds a value that is not valid JSON
- **THEN** writing it for an MCP tool or for the `telegram-bot` command throws an error that says Telegram carried out the call

##### Example: an answer holding NaN

- **GIVEN** the answer `{"ok": true, "result": {"latitude": NaN}}`
- **WHEN** it is written as text
- **THEN** the error is `Telegram carried out the call, but its answer has a value JSON cannot hold and cannot be shown. Repeating the call repeats its effect.`
