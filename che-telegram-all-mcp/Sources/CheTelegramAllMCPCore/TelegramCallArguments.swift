import CheMCPKit
@preconcurrency import TelegramAllLib

/// The call a tool stands for, nil for a tool that is not a `TelegramCall`. Throws the error of an argument that is
/// missing or breaks a rule. The server runs the call itself or hands it to the sync process (#216), so both take
/// the same arguments and give the same errors.
internal func telegramCall(tool: String, arguments args: [String: Value]) throws -> TelegramCall? {
    switch tool {
    case "send_message":
        let ids = try parseSendMessageIds(args)
        let text = try requiredString(args, "text")
        return .sendMessage(chatId: ids.chatId, text: text, replyToMessageId: ids.replyToMessageId,
                            timeoutSeconds: try parseSendWaitSeconds(args))
    case "send_document", "send_photo":
        let files = try parseSendFilesArgs(args, photo: tool == "send_photo")
        let protected = SendFileCheck.sessionProtectedDirectories()
        guard case .photo(let compress) = files.kind else {
            return .sendDocument(chatId: files.chatId, paths: files.paths, caption: files.caption,
                                 replyToMessageId: files.replyToMessageId, timeoutSeconds: files.timeoutSeconds,
                                 protectedDirectories: protected)
        }
        return .sendPhoto(chatId: files.chatId, paths: files.paths, caption: files.caption,
                          replyToMessageId: files.replyToMessageId, timeoutSeconds: files.timeoutSeconds, compress: compress,
                          protectedDirectories: protected)
    case "edit_message":
        let ids = try parseChatMessageIds(args)
        return .editMessage(chatId: ids.chatId, messageId: ids.messageId, text: try requiredString(args, "text"))
    case "delete_messages":
        return .deleteMessages(chatId: try requiredInt64(args, "chat_id"), messageIds: try requiredInt64List(args, "message_ids"),
                               revoke: args["revoke"]?.boolValue ?? true)
    case "forward_messages":
        let ids = try parseChatForwardIds(args)
        return .forwardMessages(chatId: ids.chatId, fromChatId: ids.fromChatId, messageIds: try requiredInt64List(args, "message_ids"),
                                timeoutSeconds: try parseSendWaitSeconds(args))
    case "pin_message":
        let ids = try parseChatMessageIds(args)
        return .pinMessage(chatId: ids.chatId, messageId: ids.messageId,
                           disableNotification: args["disable_notification"]?.boolValue ?? false)
    case "unpin_message":
        let ids = try parseChatMessageIds(args)
        return .unpinMessage(chatId: ids.chatId, messageId: ids.messageId)
    case "set_chat_title":
        return .setChatTitle(chatId: try requiredInt64(args, "chat_id"), title: try requiredString(args, "title"))
    case "set_chat_description":
        return .setChatDescription(chatId: try requiredInt64(args, "chat_id"), description: try requiredString(args, "description"))
    case "mark_as_read":
        return .markAsRead(chatId: try requiredInt64(args, "chat_id"), messageIds: try requiredInt64List(args, "message_ids"))
    case "create_group":
        let group = try parseCreateGroupArgs(args)
        return .createGroup(title: group.title, userIds: group.userIds)
    case "add_chat_member":
        let ids = try parseChatUserIds(args)
        return .addChatMember(chatId: ids.chatId, userId: ids.userId)
    case "get_me":
        return .getMe
    case "get_user":
        return .getUser(userId: try requiredInt64(args, "user_id"))
    case "get_contacts":
        return .getContacts(limit: try parseLimit(args, default: 200))
    case "get_chat":
        return .getChat(chatId: try requiredInt64(args, "chat_id"))
    case "get_chat_members":
        return .getChatMembers(chatId: try requiredInt64(args, "chat_id"), limit: try parseLimit(args, default: 200))
    default:
        return nil
    }
}

private func requiredString(_ args: [String: Value], _ key: String) throws -> String {
    guard let text = args[key]?.stringValue else { throw HandlerArgError(message: "\(key) is required") }
    return text
}
