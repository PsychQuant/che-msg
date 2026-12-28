# line-ax-export Specification

## Purpose

Capture the requested LINE chat using macOS accessibility without controlling the pointer. Allow explicit read-only queries over the saved text while keeping native Path 0 independent.

## Requirements

### Requirement: Control only the selected chat without the pointer

The helper SHALL NOT issue mouse events, use a clipboard, capture pixels, switch chats without an explicit title, launch LINE or type into the composer. It SHALL require an unambiguous target and check focus for each keyboard action. Inspection SHALL perform no interface action.

#### Scenario: Refuse ambiguous targets

- **WHEN** the menu does not identify a unique enabled save-chat control
- **THEN** the helper stops without invoking a command or key

##### Example: Duplicate save commands

- **GIVEN** two enabled controls labeled 儲存聊天
- **WHEN** panel is requested
- **THEN** no command is invoked

#### Scenario: Stop before unverified activation

- **WHEN** the menu disappears or loses focus during keyboard navigation
- **THEN** the helper stops before any additional key or action

##### Example: Focus moved to composer

- **GIVEN** focus moves to the chat composer after one navigation key
- **WHEN** the next transition runs
- **THEN** no activation is sent


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Confirm a new chat export

The explicit interactive export SHALL use a new private name, refuse overwriting, and report success only for a verified new export. Panel mode SHALL stop before entering or saving a filename.

#### Scenario: Verify the destination

- **WHEN** the save sheet does not confirm its location or a replacement prompt appears
- **THEN** no save or replace action is invoked

##### Example: Missing path evidence

- **GIVEN** a save sheet with no verifiable directory
- **WHEN** save is requested
- **THEN** it reports that manual intervention is needed

#### Scenario: Wait for a delayed panel

- **WHEN** accessibility is temporarily unavailable after activating the save-chat command
- **THEN** the helper waits for a verified panel without sending the command again and stops on confirmed focus loss

##### Example: Delayed foreground attribute

- **GIVEN** the helper has focused the unique command and sent Space
- **WHEN** the foreground attribute is unavailable before the save panel appears
- **THEN** the helper waits without action and panel mode stops at the verified panel

#### Scenario: Resume a verified save panel

- **WHEN** the user explicitly resumes a LINE save panel
- **THEN** the helper rejects a chat or unverified destination, verifies the panel and focus before navigating, and never replaces a previous export

##### Example: Wrong destination

- **GIVEN** an existing save panel without confirmed destination information
- **WHEN** the helper cannot verify the requested location
- **THEN** the helper stops before changing the file name or pressing Save


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Parse and query an explicit local export

The export reader SHALL read only designated regular text files, distinguish gaps from empty answers, preserve repeated messages and invalidate stale cursors. It SHALL identify the source as line-export and never report it as a native synchronized chat.

#### Scenario: Preserve chat history

- **WHEN** the caller reads a chat with repeated messages and multiline messages
- **THEN** the reader preserves the sequence, bodies, and distinct identities

##### Example: Duplicate messages

- **GIVEN** two messages 好 in the same minute
- **WHEN** the history page size is 1
- **THEN** the pages contain two different IDs

#### Scenario: Reject unrelated input

- **WHEN** a non-chat text file, symlink or oversized input is selected
- **THEN** the reader refuses to return its content

##### Example: Symbolic link

- **GIVEN** a symbolic link to another text file
- **WHEN** a query is attempted
- **THEN** the target content does not appear


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Keep exports independent from native access

The export server SHALL expose five read-only queries over designated exports without AX, network or native-store access. Only the default private export mode SHALL also expose the separate download_chat_history action and the read-only search_chat_list, which reads the LINE chat list. Other modes SHALL NOT read exports as a fallback.

#### Scenario: Discover and query exports

- **WHEN** an export session with an explicit source lists tools and searches one configured chat
- **THEN** only five read-only tools are listed and the result identifies the export source

##### Example: Search by text

- **GIVEN** an exported message containing 集合
- **WHEN** search_messages is called with 集合
- **THEN** get_chat_history contains the same message ID

---
### Requirement: Request permission explicitly

The CLI SHALL request accessibility access only during explicit setup, target only LINE when supported and check the current grant on each use. It SHALL NOT start a capture or report success based on requesting permission.

#### Scenario: Check without prompting

- **WHEN** permission is missing and the caller checks access or requests a download
- **THEN** it reports the need for setup without prompting or controlling LINE

#### Scenario: Request access to LINE

- **WHEN** the user runs --setup on a system supporting per-application grants
- **THEN** it requests only jp.naver.line.mac if needed and distinguishes a pending request from a grant

#### Scenario: Guide a user without a system prompt

- **WHEN** interactive CheLineMCP setup requests permission and access remains unavailable
- **THEN** a visible setup window offers to open System Settings and rechecks the grant without granting access on the user's behalf


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Recognize the LINE chat menu

The helper SHALL keep legacy controls, match the unique exact title 其他功能 inside structural split groups and recognize an AXDialog containing a unique save-chat command before classifying a save panel. It SHALL prefer AXPress.

#### Scenario: Distinguish adjacent controls

- **WHEN** the split group contains 撥號 and 其他功能
- **THEN** only the latter is eligible and duplicate matches block the action

#### Scenario: Classify the dialog menu

- **WHEN** a dialog contains the unique enabled 儲存聊天 command with AXPress
- **THEN** it is treated as a chat menu and invoked without a key


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Download a single chat in the background

Plain save and download_chat_history SHALL use only stable, loaded rows via accessibility while LINE remains in the background. Neither SHALL open the native save panel, activate an app, send keys, scroll, overlap captures or fall back to another source. Loss of foreground protection SHALL interrupt the operation. The separate interactive export and panel tests SHALL NOT be callable through MCP.

#### Scenario: Background save

- **WHEN** the selected chat, stable loaded rows and background state are verified
- **THEN** the download completes with aggregate counts only and no keyboard, pointer or focus operations

#### Scenario: Detect activation while closing

- **WHEN** LINE activates briefly during a capture or panel test
- **THEN** the operation fails even if a different app is frontmost again

#### Scenario: Cancel unsafe panels

- **WHEN** an explicitly requested panel test has an unknown location or a replacement alert appears
- **THEN** only an unambiguous cancel action on that panel is allowed

#### Scenario: Publish the new file privately

- **WHEN** an independently authorized new random file under verified Downloads becomes stable and parses as a LINE export
- **THEN** it is moved without overwriting into the private exports directory with owner-only access and no unrelated files are read

#### Scenario: Discover the download action

- **WHEN** the default --exports session lists tools
- **THEN** it exposes five queries and one non-read-only loaded-history action callable without arguments, with no UI interaction until explicitly invoked

#### Scenario: Forbid custom download targets

- **WHEN** a client supplies a custom path or an unsupported argument to the download action
- **THEN** it is rejected before the operation starts


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Address an open LINE window by title

The download action SHALL accept an optional chat_title to select one open chat by exact title without activating the window. Omitted titles SHALL keep the original behavior. It SHALL refuse ambiguity, changed windows and unsupported targets without falling back to another chat. It SHALL NOT log window titles or query previews.

#### Scenario: Choose a window in the background

- **WHEN** a caller explicitly names an open chat
- **THEN** only that exact window is eligible and the foreground application remains unchanged

##### Example: Two open windows

- **GIVEN** open chat windows 讀書會 and 讀書會二
- **WHEN** chat_title is 讀書會
- **THEN** the first window alone is selected

#### Scenario: Reject ambiguous or changed windows

- **WHEN** the title is blank, absent from both the windows and addressable sidebar, duplicated or changes before action
- **THEN** the request stops without using another chat


<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Register the local che-msg plugin

The che-msg marketplace SHALL provide a che-line-mcp entry that starts a local stdio export server without initiating a download, granting permission or installing software.

#### Scenario: Discover tools through the plugin

- **WHEN** the local plugin starts with a built executable
- **THEN** the client discovers the same five read queries, the chat list search and one download action as --exports

---
### Requirement: Switch to one named chat and restore

If an explicitly named chat has no open window, the server SHALL select only a unique matching sidebar control in the background and verify the exact header before capturing. It SHALL keep a verified route back to the original chat and restore it on success or failure unless interrupted by a foreground change, an unexpected panel or manual selection. It SHALL report failure on unconfirmed restoration and disclose potential read receipts. It SHALL NOT synthesize input events, select by position or read message previews to guess a title.

Both rows SHALL be found by their names before the first press. For each press the server SHALL use the row found then, as long as it is still in the list and its title still is, or starts with, the chat's name followed by `, `; otherwise it SHALL stop with `view_changed`, or `restore_unconfirmed` on the way back. It SHALL NOT look for the row by name again, because a new message changes its title.

A row title does not always say where the name ends, so the press can open another chat than the requested one. When the header names a chat whose name the pressed row's title starts with, but not the requested one, the server SHALL capture nothing, SHALL press the original chat's row again and SHALL report `other_chat_opened`; when the header then does not name the original chat, it SHALL report `restore_unconfirmed`. A header that names any other chat is a manual selection.

When the row of the open chat is taken for another chat, because of a member count in its last message, and one other row can have the name of the open chat, the server SHALL go on as with a unique name, and the way back leads to that other chat of the same name. Its header gives the same name, so the server cannot notice this and reports success. When that row turns out to be a chat with a longer name, the header does not confirm the return and the server reports `restore_unconfirmed`. The README SHALL say so.

The reply to `chat_ambiguous` SHALL say which name is not unique and which chat to rename in LINE: one of those that can have the requested name, or the open chat when its own name is not unique. The name of the open chat is looked up first, and what refuses it is reported before the requested name is looked for. When one row fits both names, the reply SHALL say so, ask the user to check the requested name, and name the open chat as the one to rename. The reply to `other_chat_opened` SHALL say that another chat was opened and may show as read. Neither SHALL contain a chat name.

#### Scenario: Restore the original conversation

- **WHEN** a uniquely named conversation is selected and confirmed
- **THEN** capture runs once and the previously selected conversation is restored even on a capture failure

##### Example: Switch then restore

- **GIVEN** original chat A and an available chat B
- **WHEN** the user requests B
- **THEN** the sequence is select B, verify B, capture B, select A, verify A

##### Example: A message arrives during the capture

| The original chat `小明` was found in a row whose title is now | Another row | The way back |
| ---------------------------------------------------------- | ----------- | ------------ |
| `小明, 好, 昨天` | `小明, 早, 昨天` | the row found before |
| `小明, 晚餐, 3人, 7點, 昨天` | `小明, 早, 昨天` | the row found before |
| `小明, 好, 明天見, 昨天` | `小明, 早, 昨天` | the row found before |
| `小美, 好, 昨天` | `小明, 早, 昨天` | none |
| `小明二, 好, 昨天` | `小明, 早, 昨天` | none |
| no title | `小明, 早, 昨天` | none |

#### Scenario: The pressed row belongs to another name

- **WHEN** the header after the press names another chat that the pressed row can be
- **THEN** the original chat is restored, nothing is captured, and the caller is told that another chat was opened

##### Example: Another reading of the pressed row

- **GIVEN** the open chat A and the row `讀書會, 二, 好, 昨天`, which belongs to the chat `讀書會, 二`
- **WHEN** the user requests `讀書會`
- **THEN** the sequence is press the row, read the header `讀書會, 二` twice, press A, verify A, and the error is `other_chat_opened`

##### Example: What the caller is told

| Reason | `type` | The message mentions |
| ------ | ------ | -------------------- |
| `chat_ambiguous` | `target_unavailable` | renaming (`改名`) |
| `other_chat_opened` | `target_unavailable` | the read receipt (`已讀`) |

#### Scenario: A name is not unique

- **WHEN** more than one row can have the name of the open chat, or the open chat has one row and more than one can have the requested name, or one row can have both
- **THEN** nothing is pressed, the reason is `chat_ambiguous`, and the message says which of the three it is

##### Example: Which name is refused

| Row titles | Open chat | `chat_title` | Refused |
| ---------- | --------- | ------------ | ------- |
| `小明, 早, 昨天`, `讀書會, 好, 昨天` and `讀書會, 5人, 好, 昨天` | `小明` | `讀書會` | the requested name |
| `小明, 早, 昨天`, `小明, 5人, 好, 昨天` and `讀書會, 好, 昨天` | `小明` | `讀書會` | the name of the open chat |
| `小明, 早, 昨天`, `小明, 好, 昨天`, `讀書會, 好, 昨天` and `讀書會, 早, 昨天` | `小明` | `讀書會` | the name of the open chat |
| `讀書會, 二, 好, 昨天` | `讀書會, 二` | `讀書會` | one row for both |

##### Example: Which chat to rename

| Refused | `reason` | The message says | The message asks to rename |
| ------- | -------- | ---------------- | -------------------------- |
| the requested name | `chat_ambiguous` | `要下載的聊天室名稱不是唯一的` | `把其中一個改名` |
| the name of the open chat | `chat_ambiguous` | `目前開著的聊天室名稱不是唯一的` | `把目前開著的聊天室改名` |
| one row for both | `chat_ambiguous` | `要下載的名稱一字不差` | `把目前開著的聊天室改名` |

#### Scenario: Return to a chat of the same name

- **WHEN** the row of the open chat is taken for another chat, one other row is a chat of the same name, and the requested name has one row of its own
- **THEN** the server switches, captures, and returns to that other chat of the same name

##### Example: The open chat's row looks like a group

- **GIVEN** the open chat `小明` in the row `小明, 晚餐, 3人, 7點, 昨天`, another chat `小明` in the row `小明, 好, 昨天`, and the row `讀書會, 早, 昨天`
- **WHEN** the user requests `讀書會`
- **THEN** the row for the way back is `小明, 好, 昨天`, and its header `小明` confirms the return; without that second row the request is refused with `chat_window_not_found`

#### Scenario: Respect manual intervention

- **WHEN** the selected conversation changes unexpectedly, the app becomes active or the original chat cannot be confirmed
- **THEN** do not force another selection or report a successful transaction

---
### Requirement: Store and query verified loaded rows

The default private export library SHALL keep original text files unchanged. It SHALL publish only confirmed observations, report partial coverage explicitly, avoid assigning send dates and allow later queries. It SHALL only append when an overlap uniquely identifies the previous history. Ambiguous, missing or insufficient evidence SHALL be reported without a GUI fallback.

#### Scenario: Save the first loaded portion

- **WHEN** there is no existing history and the selected chat provides stable supported messages
- **THEN** the library stores a private partial snapshot and queries distinguish observed and sent time

#### Scenario: Append a unique overlap

- **WHEN** exactly one prior history has a verified overlap with the loaded messages
- **THEN** only the new tail is added and a repeated read adds nothing

#### Scenario: Reject a gap or ambiguity

- **WHEN** prior data cannot be joined safely or the selected view changes
- **THEN** no unverified messages are attached to previous history and the user is told the limitation

<!-- @trace
source: add-line-ax-export
updated: 2026-12-20
code:
  - .claude-plugin/marketplace.json
  - README.md
  - che-line-mcp/Package.swift
  - che-line-mcp/README.md
  - che-line-mcp/Sources/CheLineMCP/SetupWindow.swift
  - che-line-mcp/Sources/CheLineMCP/main.swift
  - che-line-mcp/Sources/CheLineMCPCore/Catalog.swift
  - che-line-mcp/Sources/CheLineMCPCore/LineService.swift
  - che-line-mcp/Sources/CheLineMCPCore/Server.swift
  - che-line-mcp/Sources/LineBackgroundKit/BackgroundCLI.swift
  - che-line-mcp/Sources/LineBackgroundKit/Inspection.swift
  - che-line-mcp/Sources/LineBackgroundKit/MessagePane.swift
  - che-line-mcp/Sources/LineCapture/main.swift
  - che-line-mcp/Sources/LineCaptureKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineCaptureKit/AXDownloadSession.swift
  - che-line-mcp/Sources/LineCaptureKit/Accessibility.swift
  - che-line-mcp/Sources/LineCaptureKit/Actions.swift
  - che-line-mcp/Sources/LineCaptureKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineCaptureKit/Capture.swift
  - che-line-mcp/Sources/LineCaptureKit/CaptureFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatControls.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatSelection.swift
  - che-line-mcp/Sources/LineCaptureKit/ChatWindow.swift
  - che-line-mcp/Sources/LineCaptureKit/DownloadFlow.swift
  - che-line-mcp/Sources/LineCaptureKit/FolderNavigation.swift
  - che-line-mcp/Sources/LineCaptureKit/SavePanel.swift
  - che-line-mcp/Sources/LineCaptureKit/Sidebar.swift
  - che-line-mcp/Sources/LineChatKit/AX.swift
  - che-line-mcp/Sources/LineChatKit/AXChatNavigator.swift
  - che-line-mcp/Sources/LineChatKit/ActivationMonitor.swift
  - che-line-mcp/Sources/LineChatKit/ChatControls.swift
  - che-line-mcp/Sources/LineChatKit/ChatSelection.swift
  - che-line-mcp/Sources/LineChatKit/ChatWindow.swift
  - che-line-mcp/Sources/LineChatKit/LoadedDownload.swift
  - che-line-mcp/Sources/LineLocalReader/CaptureFile.swift
  - che-line-mcp/Sources/LineLocalReader/ExportReader.swift
  - che-line-mcp/Sources/LineLocalReader/LinePermission.swift
  - che-line-mcp/Sources/LineLocalReader/LoadedLibrary.swift
  - che-line-mcp/Sources/LineLocalReader/OutputDirectory.swift
  - che-line-mcp/Sources/LineLocalReader/Query.swift
  - che-line-mcp/Sources/LineLocalReader/Snapshot.swift
  - che-line-mcp/Tests/CheLineMCPCoreTests/DownloadServiceTests.swift
  - che-line-mcp/Tests/LineBackgroundTests/LoadedPaneTests.swift
  - che-line-mcp/Tests/LineCaptureTests/CaptureTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatControlTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatSelectionTests.swift
  - che-line-mcp/Tests/LineCaptureTests/ChatWindowTests.swift
  - che-line-mcp/Tests/LineCaptureTests/DownloadFlowTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/CaptureFileTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/ExportReaderTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LinePermissionTests.swift
  - che-line-mcp/Tests/LineLocalReaderTests/LoadedLibraryTests.swift
  - che-line-mcp/Tools/check_stdio.py
  - che-line-mcp/Tools/package_plugin.py
  - docs/msg-mcp-comparison.csv
  - docs/msg-mcp-protocal.md
  - plugins/che-line-mcp/.claude-plugin/plugin.json
  - plugins/che-line-mcp/.mcp.json
  - plugins/che-line-mcp/README.md
  - plugins/che-line-mcp/bin/che-line-mcp-wrapper.sh
tests:
  - che-line-mcp/Tests/ExportAcceptance/test_capture.py
  - che-line-mcp/Tests/ExportAcceptance/test_export.py
  - che-line-mcp/Tests/ExportAcceptance/test_permission.py
  - tests/che-line-mcp/test_plugin.py
-->

---
### Requirement: Read a chat name from LINE 26.7 labels

The name of the open chat SHALL be read from the elements beside the split that holds the message list and the composer. When exactly one `AXGrowArea` is among them, the label SHALL be the first `AXButton` after it that has a title; when that title belongs to a control, one of `撥號`, `其他功能`, `聊天選單`, `聊天室選單`, `Chat menu` and `Chat options`, or there is no such button or more than one `AXGrowArea`, the header SHALL give no name. Without an `AXGrowArea` the label SHALL be the only `AXStaticText` there. The text `AD` SHALL NOT be a name. A name SHALL be the label without a final `, N人`, where N is written with digits and digit-group commas; a `chat_title` SHALL be reduced the same way before it is compared.

The title of a chat list row is `<name>, <last message>, <date>`, or for a group `<name>, N人, <last message>, <date>`, and both the name and the message may hold `, `. A row title SHALL be split at `, `. When a field after the first is a member count with at least two fields after it, the row SHALL be taken for the chat named by the fields before the first such count, and for no other. When that count is part of the last message of a chat with a shorter name, this is wrong: the chat is then not found by its name, and a chat of the same name in another row is not reported as a namesake; that chat is used instead, also as the one to return to. The README SHALL say so. Otherwise a row of three or more fields can be every chat named by its first fields that leaves at least two fields, and a shorter title only the chat equal to it. When a row and its cell both have a title, both SHALL fit.

No row that can be the `chat_title` SHALL be `chat_window_not_found`. More than one SHALL be `chat_ambiguous`: the chats can have the same name. So SHALL be one row for both the requested chat and the open chat the server has to return to. These SHALL be decided before anything is pressed, for both chats. One row is accepted, and the header confirms it after the press.

A fragment stored under the title `AD` SHALL be treated as one without a title, and SHALL NOT be looked at when a capture that has a name matches the stored chat of that name. Otherwise a capture that matches such a fragment and another stored chat SHALL be `ambiguous_overlap`. It SHALL take the title of a capture that is verified against it, also when that capture adds no message.

#### Scenario: Header of a LINE 26.7 window

- **WHEN** the elements beside the message pane are an advertisement label, an `AXGrowArea` and the header's buttons
- **THEN** the name is that of the first titled button after the `AXGrowArea`, without the member count

##### Example: Headers and the name they give

| Elements beside the pane, in order | Name |
| ---------------------------------- | ---- |
| text `AD`, grow area, button without a title, button `讀書會`, button `撥號` | `讀書會` |
| text `AD`, grow area, button `讀書會, 5人`, button `撥號` | `讀書會` |
| text `AD`, grow area, button `工作, 週會, 1,204人` | `工作, 週會` |
| text `AD`, grow area, button `撥號`, button `其他功能` | none |
| text `AD`, button `讀書會` | none |
| text `讀書會` | `讀書會` |

#### Scenario: Find the row of a named chat

- **WHEN** a chat title is compared with the rows of the chat list
- **THEN** the only row that can have that title is accepted

##### Example: Rows and the title they match

| Row titles | `chat_title` | Result |
| ---------- | ------------ | ------ |
| `讀書會, 明天見, 昨天` and `讀書會二, 好, 昨天` | `讀書會` | the first row |
| `讀書會, 5人, 明天見, 昨天` | `讀書會` | that row |
| `讀書會, 5人, 好, 明天見, 昨天` | `讀書會` | that row |
| `工作, 週會, 12人, 好, 昨天` | `工作, 週會` | that row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 昨天` | `小明` | the second row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 明天見, 昨天` | `小明` | the second row |
| `讀書會, 二, 好, 昨天` | `讀書會` or `讀書會, 二` | that row |
| `讀書會, 明天見, 昨天` and `讀書會, 5人, 好, 昨天` | `讀書會` | `chat_ambiguous` |
| `讀書會, 二, 好, 昨天` and `讀書會, 好, 昨天` | `讀書會` | `chat_ambiguous` |
| a row without a title and `小明, 小華, 3人, 好, 昨天` | `小明` | `chat_window_not_found` |
| `工作, 週會, 12人, 好, 昨天` | `工作` | `chat_window_not_found` |
| `讀書會, 二, 好, 昨天` | `讀書會, 二, 好` | `chat_window_not_found` |
| `讀書會, 明天見, 昨天` | `讀書` | `chat_window_not_found` |
| `小明, 讀書會, 昨天` | `讀書會` | `chat_window_not_found` |
| `讀書會, 預覽` | `讀書會` | `chat_window_not_found` |

#### Scenario: Continue a fragment stored under the advertisement label

- **WHEN** a capture with a readable name overlaps a fragment whose stored title is `AD`
- **THEN** the fragment is continued and takes that name

##### Example: A fragment stored as AD

- **GIVEN** a stored fragment of three messages titled `AD`
- **WHEN** a capture titled `讀書會` holds those three messages and one more
- **THEN** the status is `updated`, one message is added, there is still one chat, and its title is `讀書會`

##### Example: A verified capture without news

- **GIVEN** a stored fragment of three messages titled `AD`
- **WHEN** a capture titled `讀書會` holds the same three messages
- **THEN** the status is `current`, no message is added, and the chat's title is `讀書會`

##### Example: A named chat comes first

- **GIVEN** messages 1 to 20 of one chat, of which 1 to 5 are stored as `AD` and 9 to 13 as `讀書會`
- **WHEN** a capture titled `讀書會` holds messages 1 to 20
- **THEN** messages 14 to 20 are added to `讀書會`, and the fragment `AD` stays as it was

##### Example: A capture without a name

- **GIVEN** messages 1 to 20 of one chat, of which 1 to 5 are stored as `AD` and 9 to 13 as `讀書會`
- **WHEN** a capture without a name holds messages 1 to 20
- **THEN** the error is `ambiguous_overlap`, and both chats keep their five messages

---
### Requirement: Find a chat in the LINE chat list by part of its name

The default private export mode SHALL expose the read-only tool `search_chat_list`, with a required `query` and an optional `limit` whose default is 20. The tool SHALL read the titles of the rows in the chat list of the only LINE window that shows one beside an open chat. It SHALL NOT press, select, scroll or focus anything, SHALL NOT read the message pane, and SHALL NOT ask LINE to be in the background. Other modes SHALL NOT list it.

The titles of a row SHALL be its own and that of its only child, which SHALL be an `AXCell` or, as in LINE 26.7, an `AXButton`. A row of any other shape SHALL have no title. The download SHALL find and press rows by the same rule.

LINE 26.7 replaces the button of a row while the row goes on listing the old one. When the only child no longer gives a role, the server SHALL ask the row itself which element is at the row's centre and use that one, provided that its parent is that same row. A row that LINE reports as removed SHALL be left out of every count. A row that does not answer in time SHALL count as unreadable. When only removed rows are left, the error SHALL be `chat_list_unavailable`.

A row SHALL give the name before the first `, ` of its title when the title has three or more fields separated by `, `, and the whole title otherwise. Anything after it may be the last message, also when a member count follows, so it SHALL NOT be compared or returned. When the titles of a row give different names, or an empty one, the row SHALL count as unreadable.

A name SHALL match when it contains the query. Case, full and half width, and white space SHALL NOT matter. No part of the last message or the date SHALL be compared or returned.

The result SHALL list the matching names in the order of the chat list, up to `limit`, each with `unique`, whether exactly one row with a title can be that `chat_title` by the rule of "Read a chat name from LINE 26.7 labels", and `whole_name`, which SHALL be false when more than the message and the date follow the name and the first of them is not a member count: the name may then go on, and the download has to confirm it in the header. It SHALL give the number of matches, of rows, and of rows without a readable name. `partial` SHALL be true when a row was unreadable, a match was left out, or the name of any row may go on. When nothing matches, `status` SHALL be `not_found` and the result SHALL NOT be an error; when a row was unreadable or its name may go on, a `message` SHALL say how many of each there are, that the chat may still exist, and that opening only that chat in LINE and downloading without a name works. When LINE has no chat list with 1 to 2048 rows, or finding and reading it takes more than 10 seconds, the error SHALL be `chat_list_unavailable`.

#### Scenario: Search the rows of the chat list

- **WHEN** `search_chat_list` compares a query with the rows of the chat list
- **THEN** it returns the names that contain the query

##### Example: Queries and the names they find

- **GIVEN** the row titles `小晴🌻, 明天見, 昨天`, `Study Group, 5人, 小晴到了, 昨天`, `工作, 週會, 12人, 好, 昨天` and `讀書會, 小晴, 你好, 昨天`

| `query` | Names |
| ------- | ----- |
| `小晴` | `小晴🌻` |
| `study` | `Study Group` |
| `ＳＴＵＤＹgroup` | `Study Group` |
| `工作` | `工作` |
| `週會` | none |
| `你好` | none |
| `昨天` | none |

##### Example: Rows that cannot be read are counted

- **GIVEN** the row title `讀書會, 好, 昨天`, a row whose title cannot be read and a row without a cell
- **WHEN** the query is `小晴`
- **THEN** `status` is `not_found`, `row_count` is 3, `unreadable_row_count` is 2, `partial` is true, and `message` names the 2 rows

##### Example: Rows as LINE 26.7 builds them

- **GIVEN** an `AXRow` whose only child is an `AXButton` titled `小晴🌻, 好, 昨天`
- **WHEN** the query is `小晴`, and `小晴🌻` is then looked up for a download
- **THEN** the search returns `小晴🌻`, and the download finds that button

##### Example: LINE has replaced the button of a row

- **GIVEN** a row whose only child no longer gives a role, and which has a button titled `小晴🌻, 好, 昨天` at its centre
- **WHEN** the query is `小晴`, and `小晴🌻` is then looked up for a download
- **THEN** the search returns `小晴🌻` with no unreadable row, and the download finds that button

##### Example: Rows that LINE has removed

- **GIVEN** the row title `讀書會, 好, 昨天` between two rows that LINE reports as removed
- **WHEN** the query is `小晴`
- **THEN** `row_count` is 1, `unreadable_row_count` is 0 and `partial` is false

##### Example: Two chats with one name

- **GIVEN** the row titles `讀書會, 好, 昨天`, `讀書會, 5人, 好, 昨天` and `讀書會二, 好, 昨天`
- **WHEN** the query is `讀書會`
- **THEN** the names are `讀書會`, `讀書會` and `讀書會二`, and only `讀書會二` is `unique`

##### Example: A message never passes for a name

| Row title | `小晴` finds | `unique` | `whole_name` | `4321` finds |
| --------- | ------------ | -------- | ------------ | ------------ |
| `小晴, 會議密碼 4321, 5人, 請保密, 昨天` | `小晴` | false | false | none |
| `小晴, 會議密碼 4321, 請保密, 昨天` | `小晴` | true | false | none |
| `小晴, 會議密碼 4321, 昨天` | `小晴` | true | true | none |
| `小晴, 5人, 會議密碼 4321, 昨天` | `小晴` | true | true | none |

##### Example: More matches than the limit

- **GIVEN** the row titles `讀書會一, 好, 昨天`, `讀書會二, 好, 昨天` and `讀書會三, 好, 昨天`
- **WHEN** the query is `讀書會` and the limit is 2
- **THEN** two names are returned, `match_count` is 3 and `partial` is true

#### Scenario: Offer the search only where a download is possible

- **WHEN** a client lists the tools of each export mode
- **THEN** only the default private export mode has `search_chat_list`, marked read-only

##### Example: A caller that has only part of the name

- **GIVEN** an open LINE whose chat list holds `小晴🌻`
- **WHEN** `search_chat_list` is called with `小晴`
- **THEN** the returned title is accepted as the `chat_title` of `download_chat_history`, and the message of `chat_window_not_found` names `search_chat_list`
