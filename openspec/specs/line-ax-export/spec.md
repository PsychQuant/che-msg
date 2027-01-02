# line-ax-export Specification

## Purpose

Capture the requested LINE chat using macOS accessibility without controlling the pointer. Allow explicit read-only queries over the saved text while keeping native Path 0 independent.

## Requirements

### Requirement: Control only the selected chat without the pointer

The helper SHALL NOT issue mouse events, use a clipboard, capture pixels, switch chats, launch LINE or type into the composer. It SHALL require an unambiguous target and check focus for each keyboard action. Inspection SHALL perform no interface action.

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

The download action SHALL accept an optional `chat_title`, the exact name of a chat that is open in LINE now, in the main window or in a window of its own. Names SHALL be read and compared by the rule of "Read a chat name from LINE 26.7 labels". Without a title the server SHALL use the only open chat. It SHALL refuse ambiguity, changed windows and unsupported targets without falling back to another chat. It SHALL NOT log window titles or query previews.

A name can itself end like a member count, so a `chat_title` SHALL be reduced at most once. An open chat whose name is the whole `chat_title` SHALL be used first. When the `chat_title` ends with a member count, a chat with the name before that count SHALL be used if no chat has the whole one; beside one that has it, a second chat with the shorter name and a member count in its header SHALL make the request ambiguous. All of this SHALL be decided from one reading of each open header.

The messages SHALL be read from the chat whose name was read before them. After the read, and again right before the file is written, the server SHALL check that the window still shows this chat, or report `view_changed`, and for a request with a title that no second open window fits it, or report `chat_ambiguous`. It SHALL save nothing then.

The server SHALL NOT open or select another chat. In LINE 26.7 a press on a row of the chat list brings LINE to the front, and the chat may then show as read. The executable of the server SHALL NOT be able to perform an accessibility action, and the plain save of the command line SHALL read the open chat with the same code.

When no open chat has the requested name, also when LINE has answered that it has no window at all, the server SHALL read and save nothing and SHALL report `chat_window_not_found`. The message SHALL ask the user to open the chat in LINE, to go back to the app they came from and to call again; it SHALL say that the tool does not switch by itself, because that brings LINE to the front and can show messages as read, and that `search_chat_list` finds the exact name. When more than one open window has the name, the reason SHALL be `chat_ambiguous`, and the message SHALL ask to leave only the wanted one open. When none has it, but the name of an open chat cannot be read or cannot be a `chat_title`, the reason SHALL be `chat_title_unavailable`, and the message SHALL ask to open only the wanted chat and to download without a name. A list of windows that cannot be read SHALL stay `window_unconfirmed`, and so SHALL an empty one without a title. No message SHALL contain a chat name.

#### Scenario: Choose a window in the background

- **WHEN** a caller explicitly names an open chat
- **THEN** only that exact window is eligible and the foreground application remains unchanged

##### Example: Two open windows

- **GIVEN** open chat windows 讀書會 and 讀書會二
- **WHEN** chat_title is 讀書會
- **THEN** the first window alone is selected

#### Scenario: Reject ambiguous or changed windows

- **WHEN** the title is blank, not that of an open chat, that of several open windows, or changes during the capture
- **THEN** the request stops without using another chat, and nothing is saved

##### Example: Open chats and the answer

| Open chats | `chat_title` | Result |
| ---------- | ------------ | ------ |
| none | `讀書會` | `chat_window_not_found` |
| `小明` | `讀書會` | `chat_window_not_found` |
| `小明` and `讀書會二` | `讀書會` | `chat_window_not_found` |
| `讀書會` and `讀書會` | `讀書會` | `chat_ambiguous` |
| one whose name cannot be read | `讀書會` | `chat_title_unavailable` |
| `小明` and one whose name cannot be read | `讀書會` | `chat_title_unavailable` |
| one whose name cannot be read and `讀書會` | `讀書會, 5人` | the chat `讀書會` |

##### Example: A name that ends like a member count

| Headers of the open chats | `chat_title` | Result |
| ------------------------- | ------------ | ------ |
| `研究` and `研究, 5人, 8人` | `研究, 5人` | the second |
| `研究` and `研究, 5人, 8人` | `研究, 5人, 8人` | the second |
| `研究` and `研究, 5人, 8人` | `研究` | the first |
| `研究, 5人` and `小明` | `研究, 5人` | the first |
| `小明` and `研究, 6人` | `研究, 5人` | the second |
| `研究, 5人` and `研究, 5人, 8人` | `研究, 5人` | `chat_ambiguous` |
| `研究, 6人` and `研究, 5人, 8人` | `研究, 5人` | `chat_ambiguous` |

##### Example: LINE without a window

| The list of windows | `chat_title` | Error |
| ------------------- | ------------ | ----- |
| read, and empty | `讀書會` | `chat_window_not_found` |
| read, and empty | none | `window_unconfirmed` |
| not readable | `讀書會` or none | `window_unconfirmed` |

##### Example: What the caller is told

| Reason | `type` | The message mentions |
| ------ | ------ | -------------------- |
| `chat_window_not_found` | `target_unavailable` | `沒有開著`, `打開`, `回到原本的 App`, `不會自行切換`, `前景`, `已讀`, `search_chat_list` |
| `chat_ambiguous` | `target_unavailable` | `兩個以上開著`, `只留要下載的那一個` |
| `chat_title_unavailable` | `target_unavailable` | `有開著的聊天室讀不到名稱`, `不指定名稱` |

##### Example: A change during the capture

| Event while the open chat `小明` is read | Error | Saved |
| ---------------------------------------- | ----- | ----- |
| the user opens `讀書會` | `view_changed` | nothing |
| LINE comes to the front | `line_activated` | nothing |
| the messages have a gap | `history_gap` | nothing |
| the messages come from the chat `讀書會` | `view_changed` | nothing |
| the user opens `讀書會` after the read, or right before the file is written | `view_changed` | nothing |
| a second window with the header `小明, 5人` opens after the read, or right before the file is written, and `chat_title` is `小明` | `chat_ambiguous` | nothing |

#### Scenario: A chat that is not open

- **WHEN** the requested chat is only in the chat list, or not in LINE at all
- **THEN** the server performs no action in LINE and tells the user to open the chat

##### Example: Nothing is read or saved

- **GIVEN** the open chat `小明` and an empty library
- **WHEN** `chat_title` is `讀書會`
- **THEN** the error is `chat_window_not_found`, no message is read, and the library stays empty

##### Example: No action is possible

- **GIVEN** the built executable `CheLineMCP`
- **WHEN** its imported symbols are listed
- **THEN** `AXUIElementPerformAction` is not among them

##### Example: What the tools say about themselves

- **GIVEN** the tools of the default private export mode
- **WHEN** a client reads their descriptions
- **THEN** that of `download_chat_history` says `不會自行切換聊天室` and does not mention a return to another chat, and that of `search_chat_list` says that the user opens the chat in LINE first (`先在 LINE 裡打開`)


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

The che-msg marketplace SHALL provide a che-line-mcp entry that starts a local stdio export server without opening LINE or asking for a permission. How the plugin chooses, downloads and checks the server's executable is specified in line-plugin-install.

#### Scenario: Discover tools through the plugin

- **WHEN** the local plugin starts with a built executable
- **THEN** the client discovers the same five read queries, the chat list search and one download action as --exports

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

#### Scenario: Keep stored rows when the Mac changes its time zone

- **WHEN** rows were stored in one time zone and the Mac is now in another
- **THEN** the library reads them, converts their displayed times to the current time zone before it compares them with LINE, and reports the time zone of each displayed time

##### Example: One hour later

- **GIVEN** three rows stored in Asia/Taipei, the last displayed at 08:02
- **WHEN** the Mac is in Asia/Tokyo and LINE displays the same rows one hour later, with one new row at 09:03
- **THEN** only the new row is added, and the older row keeps displayed_time 08:02 with displayed_timezone Asia/Taipei

##### Example: Past midnight

- **GIVEN** rows stored in Asia/Taipei at 23:40 to 23:42
- **WHEN** LINE displays them in Asia/Tokyo at 00:40 to 00:42
- **THEN** they match, and rows with the unconverted times answer history_gap

##### Example: A matched export keeps its time zone

- **GIVEN** a text export that matched LINE in Asia/Taipei
- **WHEN** the Mac is in Asia/Tokyo
- **THEN** the sent_at values of the export are unchanged and new rows still join it

##### Example: A match without new rows

- **GIVEN** a text export that LINE confirmed in Asia/Taipei with no new row
- **WHEN** the Mac is in Asia/Tokyo and LINE displays the same rows one hour later, with one new row
- **THEN** only the new row is added, and there is still one chat

##### Example: A time that the new zone skips

- **GIVEN** an export with a row at 02:30 on 2026-03-08
- **WHEN** the Mac is in America/New_York, where that time does not exist
- **THEN** the other chats stay readable

##### Example: Two exports matched in two zones

- **GIVEN** a library that began in Asia/Taipei and an export that first matched LINE in Asia/Tokyo
- **WHEN** the Mac is back in Asia/Taipei
- **THEN** the times of that export are still read in Asia/Tokyo

##### Example: The update file of one export

- **GIVEN** an export and an update recorded by line-background in Asia/Taipei
- **WHEN** the next update is made in Asia/Tokyo
- **THEN** the new rows are added, and the sent_at values of the export are unchanged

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

The name of the open chat SHALL be read from the elements beside the split that holds the message list and the composer. When exactly one `AXGrowArea` is among them, the label SHALL be the first `AXButton` after it that has a title; when that title belongs to a control, one of `撥號`, `其他功能`, `聊天選單`, `聊天室選單`, `Chat menu` and `Chat options`, or there is no such button or more than one `AXGrowArea`, the header SHALL give no name. Without an `AXGrowArea` the label SHALL be the only `AXStaticText` there. The text `AD` SHALL NOT be a name. A name SHALL be the label without a final `, N人`, where N is written with digits and digit-group commas; "Address an open LINE window by title" says when a `chat_title` is reduced the same way.

The title of a chat list row is `<name>, <last message>, <date>`, or for a group `<name>, N人, <last message>, <date>`, and both the name and the message may hold `, `. A row title SHALL be split at `, `. When a field after the first is a member count with at least two fields after it, the row SHALL be taken for the chat named by the fields before the first such count, and for no other. When that count is part of the last message of a chat with a shorter name, this is wrong: that row is then not reported as a namesake of another row with the shorter name. The README SHALL say so. Otherwise a row of three or more fields can be every chat named by its first fields that leaves at least two fields, and a shorter title only the chat equal to it, or to it without a final member count. When a row and its cell both have a title, both SHALL fit.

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

#### Scenario: Compare a name with the rows of the chat list

- **WHEN** a name is compared with the rows of the chat list
- **THEN** exactly the rows that can have that name count

##### Example: Rows and the names they can have

| Row titles | Name | Rows that can have it |
| ---------- | ---- | --------------------- |
| `讀書會, 明天見, 昨天` and `讀書會二, 好, 昨天` | `讀書會` | the first row |
| `讀書會, 5人, 明天見, 昨天` | `讀書會` | that row |
| `讀書會, 5人, 好, 明天見, 昨天` | `讀書會` | that row |
| `工作, 週會, 12人, 好, 昨天` | `工作, 週會` | that row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 昨天` | `小明` | the second row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 明天見, 昨天` | `小明` | the second row |
| `讀書會, 二, 好, 昨天` | `讀書會` or `讀書會, 二` | that row |
| `讀書會, 明天見, 昨天` and `讀書會, 5人, 好, 昨天` | `讀書會` | both rows |
| `讀書會, 二, 好, 昨天` and `讀書會, 好, 昨天` | `讀書會` | both rows |
| a row without a title and `小明, 小華, 3人, 好, 昨天` | `小明` | none |
| `工作, 週會, 12人, 好, 昨天` | `工作` | none |
| `讀書會, 二, 好, 昨天` | `讀書會, 二, 好` | none |
| `讀書會, 明天見, 昨天` | `讀書` | none |
| `小明, 讀書會, 昨天` | `讀書會` | none |
| `讀書會, 預覽` | `讀書會` | none |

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

The titles of a row SHALL be its own and that of its only child, which SHALL be an `AXCell` or, as in LINE 26.7, an `AXButton`. A row of any other shape SHALL have no title.

LINE 26.7 replaces the button of a row while the row goes on listing the old one. When the only child no longer gives a role, the server SHALL ask the row itself which element is at the row's centre and use that one, provided that its parent is that same row. A row that LINE reports as removed SHALL be left out of every count. A row that does not answer in time SHALL count as unreadable. When only removed rows are left, the error SHALL be `chat_list_unavailable`.

A row SHALL give the name before the first `, ` of its title when the title has three or more fields separated by `, `, and the whole title otherwise. Anything after it may be the last message, also when a member count follows, so it SHALL NOT be compared or returned. When the titles of a row give different names, or an empty one, the row SHALL count as unreadable.

A name SHALL match when it contains the query. Case, full and half width, and white space SHALL NOT matter. No part of the last message or the date SHALL be compared or returned.

The result SHALL list the matching names in the order of the chat list, up to `limit`, each with `unique`, which SHALL mean only that no other row of the list can have this name by the rule of "Read a chat name from LINE 26.7 labels", without a final member count of the name, and `whole_name`, which SHALL be false when more than the message and the date follow the name and the first of them is not a member count: the name may then go on, so it need not be the whole `chat_title`. A row without any title SHALL NOT count for `unique`; one whose titles give different names SHALL count when each of them can have the name. It SHALL give the number of matches, of rows, and of rows without a readable name. `partial` SHALL be true when a row was unreadable, a match was left out, or the name of any row may go on. When nothing matches, `status` SHALL be `not_found` and the result SHALL NOT be an error; when a row was unreadable or its name may go on, a `message` SHALL say how many of each there are, that the chat may still exist, and that opening only that chat in LINE and downloading without a name works. When LINE has no chat list with 1 to 2048 rows, or finding and reading it takes more than 10 seconds, the error SHALL be `chat_list_unavailable`. The description of the tool SHALL say that the user opens a chat in LINE before it is downloaded, and SHALL NOT promise that a result lets the download open it.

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
- **WHEN** the query is `小晴`
- **THEN** the search returns `小晴🌻` with no unreadable row

##### Example: LINE has replaced the button of a row

- **GIVEN** a row whose only child no longer gives a role, and which has a button titled `小晴🌻, 好, 昨天` at its centre
- **WHEN** the query is `小晴`
- **THEN** the search returns `小晴🌻` with no unreadable row

##### Example: Rows that LINE has removed

- **GIVEN** the row title `讀書會, 好, 昨天` between two rows that LINE reports as removed
- **WHEN** the query is `小晴`
- **THEN** `row_count` is 1, `unreadable_row_count` is 0 and `partial` is false

##### Example: Two chats with one name

- **GIVEN** the row titles `讀書會, 好, 昨天`, `讀書會, 5人, 好, 昨天` and `讀書會二, 好, 昨天`
- **WHEN** the query is `讀書會`
- **THEN** the names are `讀書會`, `讀書會` and `讀書會二`, and only `讀書會二` is `unique`

##### Example: Only other rows make a name not unique

| Row titles | `unique` of each `小晴` found |
| ---------- | ----------------------------- |
| `小晴, 晚餐, 3人, 7點, 昨天` | true |
| `小晴, 晚餐, 3人, 7點, 昨天` and `小晴, 好, 昨天` | false, true |
| `小晴, 5人` and `小晴, 5人` | false, false |
| `小晴, 5人` and `小晴, 好, 昨天` | false, false |

##### Example: Unreadable rows and a name's uniqueness

| The row beside `讀書會, 二` | `unreadable_row_count` | `unique` of `讀書會, 二` |
| --------------------------- | ---------------------- | ------------------------ |
| its own title is `讀書會, 二, 好, 昨天`, that of its cell `讀書會, 二` | 1 | false |
| no title | 1 | true |

##### Example: A message never passes for a name

| Row title | `小晴` finds | `unique` | `whole_name` | `4321` finds |
| --------- | ------------ | -------- | ------------ | ------------ |
| `小晴, 會議密碼 4321, 5人, 請保密, 昨天` | `小晴` | true | false | none |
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

- **GIVEN** a LINE in which the user has opened the chat `小晴🌻`
- **WHEN** `search_chat_list` is called with `小晴`
- **THEN** the returned title is accepted as the `chat_title` of `download_chat_history`, and the message of `chat_window_not_found` names `search_chat_list`
