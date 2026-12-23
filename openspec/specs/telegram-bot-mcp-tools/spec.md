# telegram-bot-mcp-tools Specification

## Purpose

Defines the MCP tools of `che-telegram-bot-mcp`: how each tool reads its arguments and what it answers.

## Requirements

### Requirement: send_location accepts any JSON number as a coordinate

The `send_location` tool SHALL accept any JSON number as `latitude` and as `longitude`, whether or not it is a whole number, and SHALL send it to Telegram with the same numeric value. When either coordinate is missing or is not a JSON number, the tool SHALL answer with the error `Error: latitude and longitude are required` and SHALL NOT send a request. A string SHALL NOT be read as a number, because text such as `nan` would then become a coordinate.

#### Scenario: Coordinates given as numbers

- **WHEN** `send_location` is called with a JSON number for `latitude` and for `longitude`
- **THEN** one `sendLocation` request carries both values, and the tool answers with Telegram's answer

##### Example: whole and fractional coordinates

| Arguments | Coordinates sent |
| --------- | ---------------- |
| `{"chat_id": "1", "latitude": 25, "longitude": 121.5}` | 25 and 121.5 |
| `{"chat_id": "1", "latitude": 25.0, "longitude": 121.0}` | 25 and 121 |
| `{"chat_id": "1", "latitude": 0, "longitude": -70}` | 0 and -70 |
| `{"chat_id": "1", "latitude": 25.5, "longitude": 121.25}` | 25.5 and 121.25 |

#### Scenario: Coordinate missing or not a number

- **WHEN** `send_location` is called without a JSON number for `latitude` or for `longitude`
- **THEN** the tool answers with an error and no request is sent

##### Example: missing, string, boolean and null coordinates

| Arguments | Answer |
| --------- | ------ |
| `{"chat_id": "1", "latitude": 25}` | `Error: latitude and longitude are required` |
| `{"chat_id": "1", "latitude": "25", "longitude": 121}` | the same |
| `{"chat_id": "1", "latitude": "nan", "longitude": 121}` | the same |
| `{"chat_id": "1", "latitude": true, "longitude": 121}` | the same |
| `{"chat_id": "1", "latitude": null, "longitude": 121}` | the same |
