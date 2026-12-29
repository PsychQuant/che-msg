## MODIFIED Requirements

### Requirement: Register the local che-msg plugin

The che-msg marketplace SHALL provide a che-line-mcp entry that starts a local stdio export server without opening LINE or asking for a permission. How the plugin chooses, downloads and checks the server's executable is specified in line-plugin-install.

#### Scenario: Discover tools through the plugin

- **WHEN** the local plugin starts with a built executable
- **THEN** the client discovers the same five read queries, the chat list search and one download action as --exports
