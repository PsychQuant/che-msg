## MODIFIED Requirements

### Requirement: Values that are not valid JSON are reported as errors

Before it writes a value as JSON, the package SHALL check that the value is one JSON can hold. When the answer of a tool or of a `TelegramAllLib` method holds a number that is not finite, or a type JSON has no form for, writing it SHALL throw an error that the caller can catch, and the process SHALL keep running. The answer SHALL NOT be replaced by an empty object or an empty list, because a reader takes that for "no messages". Two kinds of answer hold only text, integers, booleans and null, and are not covered: the summaries of a dump and of an archive, and the fixed answers of the authentication tools, of `logout` and of errors. For a method that has already changed something on Telegram (`sendMessage`, `editMessage`, `forwardMessages`, `createGroup`), the error SHALL say that TDLib carried out the call and that repeating it repeats its effect.

#### Scenario: Answer that JSON cannot hold

- **WHEN** an answer holds a value that is not valid JSON
- **THEN** writing it throws an error that says the answer cannot be shown
- **AND** a later answer that is valid JSON is written as usual

##### Example: values JSON cannot hold

| Answer | Result |
| ------ | ------ |
| `[{"latitude": NaN}]` | the error `The answer has a value JSON cannot hold (a number that is not finite, or an unsupported type) and cannot be shown.` |
| `{"latitude": infinity}` | the same error |
| `{"date": Date()}` | the same error |
| `[{"id": 5, "text": "嗨", "media": null}]` | `[{"id":5,"media":null,"text":"嗨"}]` |

#### Scenario: Answer of a call that changed something

- **WHEN** the answer of `sendMessage`, `editMessage`, `forwardMessages` or `createGroup` holds a value that is not valid JSON
- **THEN** the error says that TDLib carried out the call

##### Example: a sent message whose answer holds NaN

- **GIVEN** TDLib created the message, and its answer is `{"latitude": NaN}`
- **WHEN** the answer is written as text
- **THEN** the error is `TDLib carried out the call, but its answer has a value JSON cannot hold and cannot be shown. Repeating the call repeats its effect.`
