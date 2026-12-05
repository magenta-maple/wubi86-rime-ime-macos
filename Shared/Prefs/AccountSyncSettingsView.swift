import AppKit

extension Notification.Name {
    // 同步把用户词写回本地后，词条表据此刷新。
    static let meifengUserDictDidChange = Notification.Name("cn.kylebing.inputmethod.meifengwubi.userDictDidChange")
    // 词库目录切换后，单字字典列表据此重读。
    static let meifengRimeDirectoryDidChange = Notification.Name("cn.kylebing.inputmethod.meifengwubi.rimeDirectoryDidChange")
    // 自动同步开关或一轮同步结束。App 与输入法进程都要收到。
    static let meifengAutoSyncSettingChanged = Notification.Name("cn.kylebing.inputmethod.meifengwubi.autoSyncSettingChanged")
    static let meifengAutoSyncDidFinish = Notification.Name("cn.kylebing.inputmethod.meifengwubi.autoSyncDidFinish")
    // 用户词文件比上次加载新。输入法空闲时增量部署，正在打字则等编码结束。
    static let meifengUserDictNeedsReload = Notification.Name("cn.kylebing.inputmethod.meifengwubi.userDictNeedsReload")
}

/// 账户页：只负责登录。同步和扩展词库在用户词页。
final class AccountSyncSettingsView: NSView {
    private let baseField = NSTextField(string: "")
    private let emailField = NSTextField(string: "")
    private let passwordField = NSSecureTextField(string: "")
    private let accountLabel = NSTextField(wrappingLabelWithString: "")
    private let loginButton = NSButton(title: "登录", target: nil, action: nil)
    private let logoutButton = NSButton(title: "退出登录", target: nil, action: nil)
    private let longLivedCheck = NSButton(checkboxWithTitle: "长期保持登录", target: nil, action: nil)
    private let longLivedHint = NSTextField(wrappingLabelWithString: "")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let registerInfoLabel = NSTextField(wrappingLabelWithString: "")
    private let registerApplyButton = NSButton(title: "在浏览器中申请注册", target: nil, action: nil)
    private let registerSection = NSStackView()
    private let loginForm = NSStackView()
    // 登录设备：已登录时列出仍有效的会话，可逐个退出
    private let sessionsSection = NSStackView()
    private let sessionsList = NSStackView()
    private let sessionsHint = NSTextField(wrappingLabelWithString: "")
    private let sessionsStatus = NSTextField(wrappingLabelWithString: "")
    private var sessions: [WubiCloudAPI.DeviceSession] = []
    private var sessionsRequest = 0
    // 账号数据区：删除线上同步数据 / 注销账号
    private let accountDataSection = NSStackView()
    private let accountDataInfo = NSTextField(wrappingLabelWithString: "")
    private let clearSyncButton = NSButton(title: "删除线上同步数据", target: nil, action: nil)
    private let destroyAccountButton = NSButton(title: "注销账号", target: nil, action: nil)

    private var busy = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // 从用户词页返回时刷新登录状态。
    override func viewDidUnhide() {
        super.viewDidUnhide()
        refresh()
    }

    private func build() {
        baseField.placeholderString = WubiCloudConfig.defaultBaseURL
        emailField.placeholderString = "邮箱"
        passwordField.placeholderString = "密码"
        for field in [baseField, emailField, passwordField] {
            field.font = .systemFont(ofSize: 13)
        }

        loginButton.target = self
        loginButton.action = #selector(loginClicked)
        loginButton.bezelStyle = .rounded
        logoutButton.target = self
        logoutButton.action = #selector(logoutClicked)
        logoutButton.bezelStyle = .rounded

        accountLabel.font = .systemFont(ofSize: 13)
        accountLabel.preferredMaxLayoutWidth = 460
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.preferredMaxLayoutWidth = 460
        statusLabel.maximumNumberOfLines = 3

        loginForm.orientation = .vertical
        loginForm.alignment = .leading
        loginForm.spacing = 8
        longLivedCheck.state = .on
        longLivedCheck.font = .systemFont(ofSize: 13)
        longLivedHint.font = .systemFont(ofSize: 12)
        longLivedHint.textColor = .secondaryLabelColor
        longLivedHint.preferredMaxLayoutWidth = 460
        longLivedHint.stringValue = "开启后此设备保持登录，可在登录后的「登录设备」里退出。关闭后登录会在一段时间后失效。"

        loginForm.addArrangedSubview(labeled("请求地址", baseField))
        loginForm.addArrangedSubview(labeled("邮箱", emailField))
        loginForm.addArrangedSubview(labeled("密码", passwordField))
        loginForm.addArrangedSubview(longLivedCheck)
        loginForm.addArrangedSubview(longLivedHint)
        loginForm.addArrangedSubview(buttonRow([loginButton]))

        registerInfoLabel.font = .systemFont(ofSize: 12)
        registerInfoLabel.textColor = .secondaryLabelColor
        registerInfoLabel.preferredMaxLayoutWidth = 520
        registerInfoLabel.stringValue = RegistrationApplyCopy.hint

        registerApplyButton.target = self
        registerApplyButton.action = #selector(openRegisterApplyPage)
        registerApplyButton.bezelStyle = .rounded
        let registerBody = NSStackView(views: [registerInfoLabel, buttonRow([registerApplyButton])])
        registerBody.orientation = .vertical
        registerBody.alignment = .leading
        registerBody.spacing = 8
        let registerCard = makeSectionCard(title: "申请注册", content: registerBody)
        registerSection.orientation = .vertical
        registerSection.alignment = .leading
        registerSection.spacing = 0
        registerSection.translatesAutoresizingMaskIntoConstraints = false
        registerSection.addArrangedSubview(registerCard)

        clearSyncButton.target = self
        clearSyncButton.action = #selector(clearSyncClicked)
        clearSyncButton.bezelStyle = .rounded
        destroyAccountButton.target = self
        destroyAccountButton.action = #selector(destroyAccountClicked)
        destroyAccountButton.bezelStyle = .rounded
        accountDataInfo.font = .systemFont(ofSize: 12)
        accountDataInfo.textColor = .secondaryLabelColor
        accountDataInfo.preferredMaxLayoutWidth = 520
        accountDataInfo.stringValue = "删除线上同步数据：清空云端备份的个人词库，同步次数归零；本机词库和账号资料不受影响。\n注销账号：永久删除账号及全部线上数据（个人词库备份、本人提交的词条、邀请码、邮箱验证记录、本人提交的注册申请），无法登录也无法恢复；本机词库仍保留在本地。\n两项操作都需要输入完整账号邮箱后才能执行。"
        let accountDataBody = NSStackView(views: [accountDataInfo, buttonRow([clearSyncButton, destroyAccountButton])])
        accountDataBody.orientation = .vertical
        accountDataBody.alignment = .leading
        accountDataBody.spacing = 8
        let accountDataCard = makeSectionCard(title: "账号数据", content: accountDataBody)
        accountDataSection.orientation = .vertical
        accountDataSection.alignment = .leading
        accountDataSection.spacing = 0
        accountDataSection.translatesAutoresizingMaskIntoConstraints = false
        accountDataSection.addArrangedSubview(accountDataCard)

        sessionsHint.font = .systemFont(ofSize: 12)
        sessionsHint.textColor = .secondaryLabelColor
        sessionsHint.preferredMaxLayoutWidth = 520
        sessionsHint.stringValue = "可退出仍在登录的设备。退出当前设备会同时退出本机。"
        sessionsStatus.font = .systemFont(ofSize: 12)
        sessionsStatus.textColor = .secondaryLabelColor
        sessionsStatus.preferredMaxLayoutWidth = 520
        sessionsStatus.maximumNumberOfLines = 2
        sessionsStatus.isHidden = true
        sessionsList.orientation = .vertical
        sessionsList.alignment = .leading
        sessionsList.spacing = 10
        sessionsList.translatesAutoresizingMaskIntoConstraints = false
        let sessionsBody = NSStackView(views: [sessionsHint, sessionsStatus, sessionsList])
        sessionsBody.orientation = .vertical
        sessionsBody.alignment = .leading
        sessionsBody.spacing = 8
        sessionsBody.translatesAutoresizingMaskIntoConstraints = false
        let sessionsCard = makeSectionCard(title: "登录设备", content: sessionsBody)
        sessionsSection.orientation = .vertical
        sessionsSection.alignment = .leading
        sessionsSection.spacing = 0
        sessionsSection.translatesAutoresizingMaskIntoConstraints = false
        sessionsSection.isHidden = true
        sessionsSection.addArrangedSubview(sessionsCard)

        let loginBody = NSStackView(views: [accountLabel, loginForm, logoutButton, statusLabel])
        loginBody.orientation = .vertical
        loginBody.alignment = .leading
        loginBody.spacing = 8
        loginBody.translatesAutoresizingMaskIntoConstraints = false
        let loginCard = makeSectionCard(title: "登录", content: loginBody)

        let root = NSStackView(views: [
            loginCard,
            sessionsSection,
            registerSection,
            accountDataSection
        ])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
            loginCard.widthAnchor.constraint(equalTo: root.widthAnchor),
            sessionsSection.widthAnchor.constraint(equalTo: root.widthAnchor),
            registerSection.widthAnchor.constraint(equalTo: root.widthAnchor),
            accountDataSection.widthAnchor.constraint(equalTo: root.widthAnchor),
            registerCard.widthAnchor.constraint(equalTo: registerSection.widthAnchor),
            accountDataCard.widthAnchor.constraint(equalTo: accountDataSection.widthAnchor),
            sessionsCard.widthAnchor.constraint(equalTo: sessionsSection.widthAnchor),
            sessionsBody.widthAnchor.constraint(equalTo: sessionsCard.widthAnchor, constant: -28),
            sessionsList.widthAnchor.constraint(equalTo: sessionsBody.widthAnchor),
            baseField.widthAnchor.constraint(equalToConstant: 320),
            emailField.widthAnchor.constraint(equalToConstant: 320),
            passwordField.widthAnchor.constraint(equalToConstant: 320)
        ])
    }

    /// 分块外框：用 Auto Layout 容器，不用 NSBox（嵌在 Stack 里高度会算错、内容叠在一起）。
    private func makeSectionCard(title: String, content: NSView) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.alignment = .left
        titleLabel.setContentHuggingPriority(.defaultHigh, for: .vertical)

        let stack = NSStackView(views: [titleLabel, content])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setContentHuggingPriority(.required, for: .vertical)
        stack.setContentCompressionResistancePriority(.required, for: .vertical)

        let card = SectionCardView(solid: true)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.setContentHuggingPriority(.required, for: .vertical)
        card.setContentCompressionResistancePriority(.required, for: .vertical)
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            content.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return card
    }

    private func refresh(reloadSessions: Bool = true) {
        let loggedIn = WubiCloudConfig.isLoggedIn
        baseField.stringValue = WubiCloudConfig.baseURL
        if emailField.stringValue.isEmpty {
            emailField.stringValue = WubiCloudConfig.userInfo?.email ?? ""
        }
        if let user = WubiCloudConfig.userInfo, user.isLoggedIn {
            let name = user.nickname.isEmpty ? user.email : user.nickname
            accountLabel.stringValue = "已登录：\(name)"
        } else {
            accountLabel.stringValue = "未登录。与码表助手、iOS 共用 portal 账号。"
        }
        loginForm.isHidden = loggedIn
        logoutButton.isHidden = !loggedIn
        // 已登录不再展示申请注册
        registerSection.isHidden = loggedIn
        // 账号数据只在已登录时展示
        accountDataSection.isHidden = !loggedIn
        sessionsSection.isHidden = !loggedIn
        loginButton.isEnabled = !busy
        logoutButton.isEnabled = !busy
        clearSyncButton.isEnabled = !busy
        destroyAccountButton.isEnabled = !busy
        if loggedIn {
            if reloadSessions {
                loadSessions()
            } else {
                renderSessions(sessions)
            }
        } else {
            sessions = []
            sessionsRequest += 1
            renderSessions([])
            setSessionsStatus("")
        }
    }

    @objc private func openRegisterApplyPage() {
        guard let url = WubiCloudConfig.registerApplyURL else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = "无法打开申请页面，请检查请求地址"
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func loginClicked() {
        let mail = emailField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordField.stringValue
        guard !mail.isEmpty, !password.isEmpty else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = "请填写邮箱和密码"
            return
        }
        let base = baseField.stringValue
        let keep = longLivedCheck.state == .on
        guard !busy else { return }
        busy = true
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "登录中…"
        refresh()
        Task {
            do {
                let info = try await WubiCloudAPI.login(email: mail, password: password, longLived: keep, baseURL: base)
                let name = info.nickname.isEmpty ? info.email : info.nickname
                await MainActor.run {
                    self.passwordField.stringValue = ""
                    self.statusLabel.textColor = .secondaryLabelColor
                    self.statusLabel.stringValue = "登录成功：\(name)"
                    self.busy = false
                    self.refresh()
                    if UserDictAutoSync.isEnabled {
                        UserDictAutoSync.syncSoon()
                    }
                }
            } catch {
                await MainActor.run {
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = error.localizedDescription
                    self.busy = false
                    self.refresh()
                }
            }
        }
    }

    @objc private func logoutClicked() {
        WubiCloudConfig.logout()
        passwordField.stringValue = ""
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "已退出登录"
        refresh()
    }

    // 读取登录设备。后发的请求覆盖先返回的结果。
    private func loadSessions() {
        guard WubiCloudConfig.isLoggedIn else {
            sessions = []
            renderSessions([])
            setSessionsStatus("")
            return
        }
        sessionsRequest += 1
        let token = sessionsRequest
        if sessions.isEmpty {
            setSessionsStatus("正在读取…")
        }
        Task {
            do {
                let list = try await WubiCloudAPI.listSessions()
                let ordered = list.sorted { ($0.current == true ? 0 : 1) < ($1.current == true ? 0 : 1) }
                await MainActor.run {
                    guard token == self.sessionsRequest, WubiCloudConfig.isLoggedIn else { return }
                    self.sessions = ordered
                    self.renderSessions(ordered)
                    self.setSessionsStatus(ordered.isEmpty ? "暂无登录设备" : "")
                }
            } catch {
                await MainActor.run {
                    guard token == self.sessionsRequest, WubiCloudConfig.isLoggedIn else { return }
                    self.setSessionsStatus(error.localizedDescription, isError: true)
                }
            }
        }
    }

    @objc private func revokeSessionClicked(_ sender: NSButton) {
        guard !busy else { return }
        let id = sender.tag
        guard let item = sessions.first(where: { $0.id == id }) else { return }
        let name = sessionTitle(item)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "退出该设备"
        alert.informativeText = item.current == true
            ? "这是当前设备（\(name)），退出后需要重新登录。"
            : "「\(name)」上的登录会立即失效。"
        alert.addButton(withTitle: "退出")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let current = item.current == true
        busy = true
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "正在退出该设备…"
        refresh(reloadSessions: false)
        Task {
            do {
                let message = try await WubiCloudAPI.revokeSession(id: id)
                await MainActor.run {
                    if current {
                        WubiCloudConfig.logout()
                        self.passwordField.stringValue = ""
                    }
                    self.statusLabel.textColor = .systemGreen
                    self.statusLabel.stringValue = message
                    self.busy = false
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = error.localizedDescription
                    self.busy = false
                    self.refresh(reloadSessions: false)
                }
            }
        }
    }

    private func renderSessions(_ list: [WubiCloudAPI.DeviceSession]) {
        for view in sessionsList.arrangedSubviews {
            sessionsList.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        if list.isEmpty {
            return
        }
        var index = 0
        while index < list.count {
            let first = sessionRow(list[index])
            let second: NSView
            if index + 1 < list.count {
                second = sessionRow(list[index + 1])
            } else {
                second = NSView()
            }
            let row = NSStackView(views: [first, second])
            row.orientation = .horizontal
            row.alignment = .top
            row.distribution = .fillEqually
            row.spacing = 10
            row.translatesAutoresizingMaskIntoConstraints = false
            sessionsList.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: sessionsList.widthAnchor).isActive = true
            index += 2
        }
    }

    private func sessionRow(_ item: WubiCloudAPI.DeviceSession) -> NSView {
        let title = NSTextField(labelWithString: sessionTitle(item))
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.lineBreakMode = .byTruncatingMiddle
        title.maximumNumberOfLines = 1
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let badges = NSStackView()
        badges.orientation = .horizontal
        badges.alignment = .centerY
        badges.spacing = 6
        badges.setContentHuggingPriority(.required, for: .horizontal)
        badges.setContentCompressionResistancePriority(.required, for: .horizontal)
        if item.current == true {
            badges.addArrangedSubview(sessionBadge("本机", accent: true))
        }
        if item.long_lived == true {
            badges.addArrangedSubview(sessionBadge("长期", accent: false))
        }

        let head = NSStackView(views: [title, badges])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = 10
        head.distribution = .fill

        let metaCol = NSStackView()
        metaCol.orientation = .vertical
        metaCol.alignment = .leading
        metaCol.spacing = 3
        for view in sessionMetaViews(item) {
            metaCol.addArrangedSubview(view)
        }

        let button = NSButton(
            title: item.current == true ? "退出本机" : "退出此设备",
            target: self,
            action: #selector(revokeSessionClicked(_:))
        )
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.tag = item.id
        button.isEnabled = !busy

        let content = NSStackView(views: [head, metaCol, button])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false

        let card = SectionCardView(solid: false)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            head.widthAnchor.constraint(equalTo: content.widthAnchor),
            metaCol.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        return card
    }

    private func sessionBadge(_ text: String, accent: Bool) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.drawsBackground = false
        label.alignment = .center
        let tint: NSColor = accent ? .controlAccentColor : .secondaryLabelColor
        label.textColor = tint
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 4
        effectiveAppearance.performAsCurrentDrawingAppearance {
            box.layer?.backgroundColor = tint.withAlphaComponent(0.14).cgColor
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -2)
        ])
        return box
    }

    private func setSessionsStatus(_ text: String, isError: Bool = false) {
        sessionsStatus.stringValue = text
        sessionsStatus.textColor = isError ? .systemRed : .secondaryLabelColor
        sessionsStatus.isHidden = text.isEmpty
    }

    private func sessionTitle(_ item: WubiCloudAPI.DeviceSession) -> String {
        let name = compactDeviceName(item.device_name)
        if !name.isEmpty { return name }
        let client = item.client?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !client.isEmpty { return clientLabel(client) }
        return "未知设备"
    }

    /// 设备名过长（常见于 UA）时截断；已知浏览器 UA 换成简短描述。
    private func compactDeviceName(_ raw: String?) -> String {
        let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return "" }
        let lower = name.lowercased()
        if lower.contains("mozilla/") || lower.contains("applewebkit") {
            if lower.contains("edg/") { return "Edge 浏览器" }
            if lower.contains("chrome/") { return "Chrome 浏览器" }
            if lower.contains("firefox/") { return "Firefox 浏览器" }
            if lower.contains("safari/") && !lower.contains("chrome/") { return "Safari 浏览器" }
            return "网页浏览器"
        }
        if name.count > 36 {
            let prefix = name.prefix(18)
            let suffix = name.suffix(12)
            return "\(prefix)…\(suffix)"
        }
        return name
    }

    private func sessionMetaViews(_ item: WubiCloudAPI.DeviceSession) -> [NSView] {
        var views: [NSView] = []
        var platform: [String] = []
        if let client = item.client?.trimmingCharacters(in: .whitespacesAndNewlines), !client.isEmpty {
            let labeled = clientLabel(client)
            if labeled != sessionTitle(item) {
                platform.append(labeled)
            }
        }
        if let ip = item.ip?.trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty {
            platform.append(ip)
        }
        if !platform.isEmpty {
            views.append(sessionMetaText(platform.joined(separator: " · ")))
        }
        if let created = formatSessionTime(item.created_at) {
            views.append(sessionTimeRow(label: "登录", absolute: created, relative: formatSessionRelative(item.created_at)))
        }
        if let used = formatSessionTime(item.last_used_at) {
            views.append(sessionTimeRow(label: "最近使用", absolute: used, relative: formatSessionRelative(item.last_used_at)))
        }
        if item.long_lived != true {
            if let exp = formatSessionTime(item.expires_at) {
                views.append(sessionTimeRow(label: "到期", absolute: exp, relative: nil))
            } else {
                views.append(sessionMetaText("会过期"))
            }
        }
        return views
    }

    private func sessionMetaText(_ text: String) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// 标签固定宽、绝对时间等宽数字对齐；相对时间用更浅的颜色跟在后面。
    private func sessionTimeRow(label: String, absolute: String, relative: String?) -> NSView {
        let key = NSTextField(labelWithString: label)
        key.font = .systemFont(ofSize: 11)
        key.textColor = .secondaryLabelColor
        key.alignment = .left
        key.setContentHuggingPriority(.required, for: .horizontal)
        key.setContentCompressionResistancePriority(.required, for: .horizontal)
        key.widthAnchor.constraint(equalToConstant: 56).isActive = true

        let value = NSTextField(labelWithString: absolute)
        value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        value.textColor = .secondaryLabelColor
        value.setContentHuggingPriority(.required, for: .horizontal)
        value.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = NSStackView(views: [key, value])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 8
        if let relative, !relative.isEmpty {
            let ago = NSTextField(labelWithString: relative)
            ago.font = .systemFont(ofSize: 11)
            ago.textColor = .tertiaryLabelColor
            ago.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            row.addArrangedSubview(ago)
        }
        return row
    }

    private func formatSessionTime(_ raw: String?) -> String? {
        let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }
        // 已是「yyyy-MM-dd HH:mm:ss」时去掉秒，更紧凑
        if text.count >= 19,
           text[text.index(text.startIndex, offsetBy: 4)] == "-",
           text[text.index(text.startIndex, offsetBy: 10)] == " " {
            return String(text.prefix(16))
        }
        return text
    }

    private func formatSessionRelative(_ raw: String?) -> String? {
        let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }
        guard let date = parseSessionDate(text) else { return text }
        let sec = max(0, Int(Date().timeIntervalSince(date)))
        switch sec {
        case ..<60: return "刚刚"
        case ..<3600: return "\(sec / 60) 分钟前"
        case ..<86_400: return "\(sec / 3600) 小时前"
        default: return "\(sec / 86_400) 天前"
        }
    }

    private func parseSessionDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return ISO8601DateFormatter().date(from: text)
    }

    private func clientLabel(_ client: String) -> String {
        switch client {
        case "wubi86-ios": return "iOS 输入法"
        case "wubi86-macos": return "macOS 输入法"
        case "wubi86-windows": return "Windows 输入法"
        case "wubi86-android": return "Android 输入法"
        case "wubi-dict-editor": return "码表助手"
        case "ios-wubi-manager": return "注册管理"
        case "diary-vue": return "日记网页"
        case "diary-ios": return "日记 iOS"
        default: return client
        }
    }

    // 删除线上同步数据：只清空云端个人词库，账号保持登录；需输入完整账号邮箱确认
    @objc private func clearSyncClicked() {
        guard !busy else { return }
        guard let mail = confirmByEmail(
            title: "删除线上同步数据",
            message: "云端备份的个人词库会被删除，同步次数归零。本机词库和账号资料不受影响，下次自动同步时会重新上传本机词库。",
            confirmTitle: "删除"
        ) else { return }
        busy = true
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "正在删除线上同步数据…（\(mail)）"
        refresh()
        Task {
            do {
                let message = try await WubiCloudAPI.clearSyncData()
                await MainActor.run {
                    self.statusLabel.textColor = .systemGreen
                    self.statusLabel.stringValue = message
                    self.busy = false
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = error.localizedDescription
                    self.busy = false
                    self.refresh()
                }
            }
        }
    }

    // 注销账号：先输入完整邮箱，再在服务端删除全部用户数据并清本地登录态
    @objc private func destroyAccountClicked() {
        guard !busy else { return }
        guard confirmByEmail(
            title: "注销账号",
            message: "注销会永久删除账号资料、云端个人词库、本人提交的词条、邀请码、邮箱验证记录和本人提交的注册申请。注销后无法登录，也无法恢复；本机词库仍保留在本地。",
            confirmTitle: "永久注销"
        ) != nil else { return }
        busy = true
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "正在注销…"
        refresh()
        Task {
            do {
                let message = try await WubiCloudAPI.destroyAccount()
                await MainActor.run {
                    WubiCloudConfig.logout()
                    self.passwordField.stringValue = ""
                    self.statusLabel.textColor = .secondaryLabelColor
                    self.statusLabel.stringValue = message
                    self.busy = false
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = error.localizedDescription
                    self.busy = false
                    self.refresh()
                }
            }
        }
    }

    // 破坏性操作确认：要求完整输入当前账号邮箱，一致才返回输入的邮箱，否则返回 nil
    private func confirmByEmail(title: String, message: String, confirmTitle: String) -> String? {
        let expected = (WubiCloudConfig.userInfo?.email ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expected.isEmpty else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = "没有读到账号邮箱，请重新登录后再试"
            return nil
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message + "\n\n请输入账号邮箱 \(expected) 以确认。"
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: "取消")
        // 邮箱输入框放在按钮下方，和系统确认框的输入习惯一致
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "输入账号邮箱"
        field.font = .systemFont(ofSize: 13)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed.lowercased() == expected.lowercased() else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = "邮箱不一致，操作已取消"
            return nil
        }
        return typed
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func labeled(_ title: String, _ field: NSTextField) -> NSView {
        let caption = NSTextField(labelWithString: title)
        caption.font = .systemFont(ofSize: 12)
        caption.widthAnchor.constraint(equalToConstant: 64).isActive = true
        let row = NSStackView(views: [caption, field])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func buttonRow(_ buttons: [NSButton]) -> NSView {
        let row = NSStackView(views: buttons)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }
}

/// 分区外框 / 登录设备卡片：浅底+描边，跟随系统外观刷新边框色。
private final class SectionCardView: NSView {
    private let solid: Bool

    init(solid: Bool = true) {
        self.solid = solid
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = solid ? 10 : 8
        layer?.borderWidth = 1
        applyChrome()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyChrome()
    }

    private func applyChrome() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill = solid
                ? NSColor.controlBackgroundColor
                : NSColor.controlBackgroundColor.withAlphaComponent(0.55)
            layer?.backgroundColor = fill.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}

/// 用户词页顶部一条：用户词同步和扩展词库的状态与按钮，高度不随窗口拉伸。
final class UserLexiconCloudBar: NSView {
    private let accountMeta = NSTextField(labelWithString: "")
    private let extraMeta = NSTextField(labelWithString: "")
    private let compareButton = NSButton(title: "对比差异", target: nil, action: nil)
    private let mergeButton = NSButton(title: "增量合并", target: nil, action: nil)
    // 箭头指向被覆盖的一侧：本地 → 云端，本地 ← 云端。
    private let uploadButton = NSButton(title: "本地 → 云端", target: nil, action: nil)
    private let downloadButton = NSButton(title: "本地 ← 云端", target: nil, action: nil)
    private let extraButton = NSButton(title: "获取扩展词库", target: nil, action: nil)
    private let autoSyncCheck = NSButton(checkboxWithTitle: "自动同步", target: nil, action: nil)
    private let syncStatus = NSTextField(labelWithString: "")
    private let extraStatus = NSTextField(labelWithString: "")
    private let syncIdleLoggedOut = "请先在「账户」页登录"
    private let syncIdleLoggedIn = "先对比，再合并或覆盖"
    private let syncIdleAuto = "自动同步：启动时、改词约 3 秒后、每 10 分钟；词库有变化就重新加载"
    private let extraIdle = "获取后覆盖本地"

    private var busy = false
    private var autoSyncObserver: NSObjectProtocol?
    private var remoteYaml: String?
    private var remoteDocument: UserDictDocument?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
        refresh()
        autoSyncObserver = DistributedNotificationCenter.default().addObserver(
            forName: .meifengAutoSyncDidFinish,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.showStoredAutoSyncResult()
        }
    }

    deinit {
        if let autoSyncObserver {
            DistributedNotificationCenter.default().removeObserver(autoSyncObserver)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // 从账户页登录后切回来时更新按钮可用状态。
    override func viewDidUnhide() {
        super.viewDidUnhide()
        refresh()
    }

    private func build() {
        autoSyncCheck.target = self
        autoSyncCheck.action = #selector(autoSyncChanged(_:))
        autoSyncCheck.controlSize = .small
        autoSyncCheck.toolTip = "打开后：输入法启动时同步一次；本地用户词改动约 3 秒后同步；运行中每 10 分钟同步一次。本地词库比上次加载新时会重新加载，正在输入则等这次打完。两边都改过的同一条不会自动覆盖。"
        wire(compareButton, #selector(compareClicked), tip: "拉取云端用户词，只对比不改词库")
        wire(mergeButton, #selector(mergeClicked), tip: "保留本地词条，并入云端多出的词")
        wire(uploadButton, #selector(uploadClicked), tip: "用本地用户词覆盖云端")
        wire(downloadButton, #selector(downloadClicked), tip: "用云端用户词覆盖本地")
        wire(extraButton, #selector(extraClicked), tip: "用线上扩展词库覆盖本地文件，不在此查看或编辑")

        styleStatus(syncStatus)
        styleStatus(extraStatus)

        let syncRow = makeRow(
            symbol: "arrow.triangle.2.circlepath",
            title: "用户词同步",
            meta: accountMeta,
            buttons: [autoSyncCheck, compareButton, mergeButton, uploadButton, downloadButton],
            status: syncStatus
        )
        let extraRow = makeRow(
            symbol: "square.and.arrow.down",
            title: "扩展词库",
            meta: extraMeta,
            buttons: [extraButton],
            status: extraStatus
        )
        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true

        let stack = NSStackView(views: [syncRow, divider, extraRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        // 必须按内容定高。交给 NSBox 时会被父视图拉高，词条表就被挤没。
        stack.setContentHuggingPriority(.required, for: .vertical)
        stack.setContentCompressionResistancePriority(.required, for: .vertical)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for row in [syncRow, divider, extraRow] {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ])
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
        applyChrome()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyChrome()
    }

    // 边框和底色跟着亮暗外观走。
    private func applyChrome() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        }
    }

    private func refresh() {
        let loggedIn = WubiCloudConfig.isLoggedIn
        if let user = WubiCloudConfig.userInfo, user.isLoggedIn {
            let name = user.nickname.isEmpty ? user.email : user.nickname
            accountMeta.stringValue = name
            accountMeta.textColor = .secondaryLabelColor
        } else {
            accountMeta.stringValue = "未登录"
            accountMeta.textColor = .secondaryLabelColor
        }
        let count = ExtraDictUpdater.localEntryCount()
        extraMeta.stringValue = "\(count) 条"
        let syncEnabled = loggedIn && !busy
        for button in [compareButton, mergeButton, uploadButton, downloadButton] {
            button.isEnabled = syncEnabled
        }
        extraButton.isEnabled = !busy
        autoSyncCheck.state = UserDictAutoSync.isEnabled ? .on : .off
        if !loggedIn {
            setStatus(syncStatus, syncIdleLoggedOut)
        } else if isIdleSyncStatus(syncStatus.stringValue) {
            if UserDictAutoSync.isEnabled, UserDictAutoSync.lastResult != nil {
                showStoredAutoSyncResult()
            } else {
                setStatus(syncStatus, UserDictAutoSync.isEnabled ? syncIdleAuto : syncIdleLoggedIn)
            }
        }
        if extraStatus.stringValue.isEmpty || extraStatus.stringValue == extraIdle {
            setStatus(extraStatus, extraIdle)
        }
    }

    @objc private func autoSyncChanged(_ sender: NSButton) {
        UserDictAutoSync.install()
        UserDictAutoSync.isEnabled = sender.state == .on
        if sender.state == .on {
            let text = WubiCloudConfig.isLoggedIn
                ? "自动同步已打开"
                : "自动同步已打开，登录后才会开始"
            setStatus(syncStatus, text, tone: WubiCloudConfig.isLoggedIn ? .success : .idle)
        } else {
            setStatus(syncStatus, "自动同步已关闭")
        }
    }

    // 别盖住刚做完的手动同步结果；只刷新空闲说明和上一轮自动同步。
    private func isIdleSyncStatus(_ text: String) -> Bool {
        text.isEmpty || text == syncIdleLoggedOut || text == syncIdleLoggedIn || text == syncIdleAuto
    }

    private func showStoredAutoSyncResult() {
        guard isIdleSyncStatus(syncStatus.stringValue) || syncStatus.stringValue.hasPrefix("自动同步"),
              let last = UserDictAutoSync.lastResult else { return }
        switch last.tone {
        case .success:
            setStatus(syncStatus, last.text, tone: .success)
        case .error:
            setStatus(syncStatus, last.text, tone: .error)
        case .attention:
            setStatus(syncStatus, last.text, tone: .attention)
        }
    }

    @objc private func compareClicked() {
        run("对比中…") {
            try await CloudDictSync.compare()
        } apply: { [weak self] outcome in
            guard let self else { return }
            self.remoteYaml = outcome.remoteYaml
            self.remoteDocument = outcome.remoteDocument
            self.setStatus(self.syncStatus, "对比完成：\(outcome.summary)", tone: .success)
            self.presentCompare(outcome)
        }
    }

    // 差异放进可滚动弹窗，并在这里选择合并或覆盖。
    private func presentCompare(_ outcome: CloudDictSync.CompareOutcome) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "用户词差异"
        alert.informativeText = outcome.summary
        let report = outcome.diff.detailReport()
        if !report.isEmpty {
            alert.accessoryView = diffTextView(report)
        }

        let steps = compareSteps(for: outcome.diff)
        for step in steps {
            alert.addButton(withTitle: step.title)
        }
        alert.addButton(withTitle: "关闭")

        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard steps.indices.contains(index) else { return }
            switch steps[index].action {
            case .merge: self.mergeClicked()
            case .upload: self.uploadClicked()
            case .download: self.downloadClicked()
            }
        }
        if let window = window {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            let response = alert.runModal()
            DispatchQueue.main.async { finish(response) }
        }
    }

    private enum CompareAction {
        case merge, upload, download
    }

    // 没有云端备份时只能上传；完全一致时只留关闭。
    private func compareSteps(for diff: DictSyncDiff.Result) -> [(title: String, action: CompareAction)] {
        if !diff.hasRemote {
            return [("上传到云端", .upload)]
        }
        if diff.isIdentical {
            return []
        }
        return [
            ("增量合并", .merge),
            ("本地 → 云端", .upload),
            ("本地 ← 云端", .download)
        ]
    }

    private func diffTextView(_ text: String) -> NSView {
        let lineCount = text.components(separatedBy: "\n").count
        let height = min(260, max(64, CGFloat(lineCount) * 18 + 20))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: height))
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: height))
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.string = text
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 508, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = textView
        return scroll
    }

    @objc private func mergeClicked() {
        let remote = remoteDocument
        run("合并中…") {
            try await CloudDictSync.merge(remote: remote)
        } done: { [weak self] in
            self?.finishWrite(userDictChanged: true)
        }
    }

    @objc private func uploadClicked() {
        run("上传中…") {
            try await CloudDictSync.uploadLocal()
        }
    }

    @objc private func downloadClicked() {
        let cached = remoteYaml
        run("下载中…") {
            try await CloudDictSync.download(cachedYaml: cached)
        } done: { [weak self] in
            self?.finishWrite(userDictChanged: true)
        }
    }

    @objc private func extraClicked() {
        run("正在获取扩展词库…", status: extraStatus) {
            let result = try await CloudDictSync.pullExtra()
            if result.added == 0 {
                return "获取完成：没有新增，扩展词库共 \(result.wordCount) 条"
            }
            return "获取完成：新增 \(result.added) 条，扩展词库共 \(result.wordCount) 条"
        } done: { [weak self] in
            self?.finishWrite(status: self?.extraStatus, userDictChanged: false)
            self?.extraMeta.stringValue = "\(ExtraDictUpdater.localEntryCount()) 条"
        }
    }

    // 写回本地后立刻部署；没有引擎时提示从菜单部署。
    private func finishWrite(status: NSTextField? = nil, userDictChanged: Bool) {
        let target = status ?? syncStatus
        let deploy = deployNow()
        let text = target.stringValue.isEmpty ? deploy.message : "\(target.stringValue)。\(deploy.message)"
        // 写入已经成功时用绿色；部署失败则改成红色，避免看起来像已经生效。
        setStatus(target, text, tone: deploy.ok ? .success : .error)
        if userDictChanged {
            NotificationCenter.default.post(name: .meifengUserDictDidChange, object: nil)
        }
    }

    private func deployNow() -> (ok: Bool, message: String) {
        guard let actions = IMESettingsControls.lexiconActions else {
            return (false, "请从输入法菜单选择「部署」使其生效")
        }
        let result = actions.deploy()
        return (result.ok, result.message)
    }

    private func run<T>(
        _ pending: String,
        status: NSTextField? = nil,
        work: @escaping () async throws -> T,
        apply: ((T) -> Void)? = nil,
        done: (() -> Void)? = nil
    ) {
        guard !busy else { return }
        busy = true
        let label = status ?? syncStatus
        setStatus(label, pending)
        refresh()
        Task {
            do {
                let value = try await work()
                await MainActor.run {
                    if let text = value as? String {
                        self.setStatus(label, text, tone: .success)
                    }
                    apply?(value)
                    done?()
                    self.busy = false
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.setStatus(label, error.localizedDescription, tone: .error)
                    self.busy = false
                    self.refresh()
                }
            }
        }
    }

    private func wire(_ button: NSButton, _ action: Selector, tip: String) {
        button.target = self
        button.action = action
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.toolTip = tip
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    private func styleStatus(_ label: NSTextField) {
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.alignment = .left
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 2
        label.cell?.truncatesLastVisibleLine = true
        // 先给一个够用的宽度，layout 里再按实际行宽收紧。
        label.preferredMaxLayoutWidth = 640
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        let click = NSClickGestureRecognizer(target: self, action: #selector(statusClicked(_:)))
        label.addGestureRecognizer(click)
    }

    override func layout() {
        super.layout()
        let width = max(160, bounds.width - 24)
        syncStatus.preferredMaxLayoutWidth = width
        extraStatus.preferredMaxLayoutWidth = width
    }

    // 一行放不下时点文字，弹出完整说明。
    @objc private func statusClicked(_ gesture: NSClickGestureRecognizer) {
        guard let label = gesture.view as? NSTextField else { return }
        let text = label.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let pop = NSPopover()
        pop.behavior = .transient
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: 12)
        field.preferredMaxLayoutWidth = 340
        let measured = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 340, height: 2000)).height ?? 40
        let height = min(200, max(36, measured))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 364, height: height + 16))
        field.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 12),
            field.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -12),
            field.topAnchor.constraint(equalTo: host.topAnchor, constant: 8),
            field.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -8)
        ])
        let controller = NSViewController()
        controller.view = host
        pop.contentSize = host.frame.size
        pop.contentViewController = controller
        pop.show(relativeTo: label.bounds, of: label, preferredEdge: .maxY)
    }

    private enum StatusTone {
        case idle, success, error, attention
    }

    // 闲置灰色，成功绿色，失败红色，需要处理的冲突用橙色。
    private func setStatus(_ label: NSTextField, _ text: String, tone: StatusTone = .idle) {
        switch tone {
        case .idle:
            label.textColor = .secondaryLabelColor
        case .success:
            label.textColor = .systemGreen
        case .error:
            label.textColor = .systemRed
        case .attention:
            label.textColor = .systemOrange
        }
        label.stringValue = text
        label.toolTip = text.isEmpty ? nil : text + "\n点击查看全文"
    }

    // 切到用户词页或窗口再次显示时调用。
    func refreshForDisplay() {
        refresh()
    }

    // 按钮占上面一行，说明独占下面整行，点文字可看全文。
    private func makeRow(symbol: String, title: String, meta: NSTextField, buttons: [NSButton], status: NSTextField) -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        icon.contentTintColor = .controlAccentColor
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 14),
            icon.heightAnchor.constraint(equalToConstant: 14)
        ])

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true

        meta.font = .systemFont(ofSize: 11)
        meta.textColor = .secondaryLabelColor
        meta.lineBreakMode = .byTruncatingTail
        meta.setContentHuggingPriority(.required, for: .horizontal)
        meta.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        meta.widthAnchor.constraint(lessThanOrEqualToConstant: 96).isActive = true

        let buttonRow = NSStackView(views: buttons)
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 6
        buttonRow.setContentHuggingPriority(.required, for: .horizontal)
        buttonRow.setContentCompressionResistancePriority(.required, for: .horizontal)

        let controls = NSStackView(views: [icon, titleLabel, meta, buttonRow])
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 8

        let column = NSStackView(views: [controls, status])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        column.setContentHuggingPriority(.required, for: .vertical)
        controls.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        status.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }
}
