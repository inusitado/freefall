import FreefallClient
import FreefallCore
import SwiftUI

/// One explicit choice, with no model discovery or test requests for credentials.
struct ProviderOnlyView: View {
    @ObservedObject var state: AppState
    let done: () -> Void
    @ViewState private var key = KeychainDraft()
    @ViewState private var error: String?
    private struct Choice: Identifiable {
        let id: ProcessIdentity
        let name: String
        let path: String
    }
    @ViewState private var apps: [Choice] = []
    @ViewState private var choice: ProcessIdentity?

    private func reload() {
        let own = ProcessInfo.processInfo.processIdentifier
        apps = NSWorkspace.shared.runningApplications.compactMap { app -> Choice? in
            guard app.activationPolicy == .regular, app.processIdentifier != own,
                  let id = ProcessIdentity.of(app.processIdentifier), let name = app.localizedName,
                  let path = app.bundleURL?.path else { return nil }
            return Choice(id: id, name: name, path: path)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if !apps.contains(where: { $0.id == choice }) { choice = nil }
    }

    private var chosenApp: Choice? { apps.first { $0.id == choice } }
    @StateObject private var permissions = PermissionsModel()

    private var selected: BrainLaunch.Provider { BrainLaunch.provider(named: state.provider) }
    private var host: String? { ProviderOnly.hosts[state.provider] }
    private var canStart: Bool {
        guard BrainLaunch.providerOnlyKey(state.providerSpec).valid else { return false }
        if selected.scripted { return true }
        return host != nil && permissions.screen && permissions.accessibility
            && (state.captureMode == .screen || chosenApp != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Privacidade do Freefall", systemImage: "lock.shield.fill")
                .font(.title2.weight(.semibold)).foregroundStyle(P.canopy)
            Text("Escolha o único destino desta sessão. Cada ação em outro aplicativo exige sua autorização.")
                .fixedSize(horizontal: false, vertical: true)
            Form {
                Picker("Provedor", selection: Binding(get: { state.provider }, set: { name in
                    state.disconnectProtected()
                    key = KeychainDraft()
                    error = nil
                    state.provider = name
                    state.model = BrainLaunch.provider(named: name).defaultModel
                })) {
                    Text("Demo · sem rede").tag("Demo")
                    ForEach(ProviderOnly.hosts.keys.sorted(), id: \.self) { Text($0).tag($0) }
                }
                if let host, let account = selected.keyAccount {
                    LabeledContent("Destino HTTPS") { Text(verbatim: host).font(.system(.body, design: .monospaced)) }
                    TextField("Modelo", text: $state.model).autocorrectionDisabled()
                    SecureField(KeychainStore.has(account: account) ? "Chave salva · digite para substituir" : "Chave da API",
                                text: $key.value)
                    Picker("Compartilhar", selection: $state.captureMode) {
                        Text("Um aplicativo").tag(CaptureMode.app)
                        Text("Tela inteira").tag(CaptureMode.screen)
                    }
                    if state.captureMode == .app {
                        Picker("Aplicativo", selection: $choice) {
                            Text("Selecione").tag(nil as ProcessIdentity?)
                            ForEach(apps) { app in
                                Text(verbatim: "\(app.name) · PID \(app.id.pid)").tag(Optional(app.id))
                            }
                        }
                        if let chosenApp { Text(verbatim: chosenApp.path).font(.caption).textSelection(.enabled) }
                        Button("Atualizar lista") { reload() }
                    }
                    if state.captureMode == .screen {
                        Text("Para clicar e digitar, compartilhe um único app. Com a tela inteira, você pode pedir orientações e autorizar aberturas.")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button(permissions.screen ? "Tela liberada" : "Permitir gravação da tela") {
                            PermissionsModel.open("Privacy_ScreenCapture")
                        }.disabled(permissions.screen)
                        Button(permissions.accessibility ? "Acessibilidade liberada" : "Permitir acessibilidade") {
                            PermissionsModel.open("Privacy_Accessibility")
                        }.disabled(permissions.accessibility)
                    }
                }
            }
            .disabled(state.status == .connecting || state.status == .connected)
            if host != nil {
                Text("Ao autorizar, o provedor poderá receber seus pedidos, imagens da tela ou das janelas do app escolhido e texto visível nelas. A chave fica nas Chaves do Mac. Para trocar de provedor, desconecte primeiro.")
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("O Demo usa uma imagem simulada, sem capturar a tela nem executar ações.")
            }
            Text("Voz, Live, controle externo, atualizações e serviços intermediários estão desativados. Os apps que você autorizar podem usar a própria rede.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error { Text(verbatim: error).foregroundStyle(.red) }
            HStack {
                Button("Desconectar") { state.disconnectProtected() }
                Spacer()
                Button(selected.scripted ? "Usar Demo" : "Autorizar somente \(state.provider)") { start() }
                    .buttonStyle(.borderedProminent).tint(P.canopy)
                    .disabled(!canStart || state.status == .connecting || state.status == .connected)
            }
        }
        .padding(28).frame(width: 560).fixedSize(horizontal: false, vertical: true)
        .onAppear { choice = state.authorizedProcess; reload(); permissions.poll() }
        .onDisappear { key = KeychainDraft(); permissions.stopPolling() }
    }

    private func start() {
        guard canStart else { return }
        if !selected.scripted && state.captureMode == .app {
            guard let app = chosenApp, ProcessIdentity.of(app.id.pid) == app.id else {
                error = "O aplicativo mudou. Atualize a lista e escolha novamente."
                return
            }
            state.privateApp = app.name
            state.authorizedProcess = app.id
        } else {
            state.authorizedProcess = nil
        }
        if let account = selected.keyAccount {
            if key.canSave {
                guard key.save(using: { KeychainStore.save($0, account: account) }) else {
                    error = "Não foi possível salvar a chave no Mac."
                    return
                }
                AppState.keyPresence.clear()
            }
            guard KeychainStore.has(account: account) else {
                error = "Digite uma chave de API para este provedor."
                return
            }
        }
        error = nil
        state.authorizedSpec = state.brainProviderSpec
        state.authorizedCapture = state.captureMode
        state.consent = Disclosure.Consent(accepted: Set(state.shownRecipients))
        state.needsDisclosure = false
        state.onboarded = true
        state.recordStatus()
        state.connect()
        done()
    }
}
