import SwiftUI

/// Settings: who you're signed in as, the embedded streaming-server status, subtitles, and app info.
/// Mirrors the official tvOS app's Settings sections, on the StremioX design system.
struct SettingsView: View {
    @AppStorage(SXCopy.key) private var interfaceLanguage = "auto"
    @EnvironmentObject private var account: StremioAccount
    @EnvironmentObject private var core: CoreBridge
    @EnvironmentObject private var theme: ThemeManager
    @ObservedObject private var updates = UpdateChecker.shared
    @EnvironmentObject private var profiles: ProfileStore
    @State private var serverOnline: Bool?
    @AppStorage("stremiox.forceSDRTonemap") private var forceSDRTonemap = false
    @State private var showRestartConfirm = false
    @State private var editingProfile: UserProfile?
    @AppStorage(SubtitleStyle.Key.font) private var subFont = SubtitleStyle.defaultFont
    @AppStorage(SubtitleStyle.Key.size) private var subSize = SubtitleStyle.defaultSize
    @AppStorage(SubtitleStyle.Key.sizeScale) private var subSizeScale = 1.0
    @AppStorage(SubtitleStyle.Key.color) private var subColor = SubtitleStyle.defaultColor
    @AppStorage(SubtitleStyle.Key.background) private var subBackground = SubtitleStyle.defaultBackground
    @AppStorage(TrackPreferences.Key.forced) private var prefForced = TrackPreferences.ForcedPolicy.forced.rawValue
    @AppStorage(TrackPreferences.Key.audio) private var prefAudioLang = TrackPreferences.deviceLanguages.first ?? "en"
    @AppStorage(TrackPreferences.Key.subtitle) private var prefSubLang = TrackPreferences.deviceLanguages.first ?? "en"
    @AppStorage(PlaybackSettings.Key.directLinksOnly) private var directLinksOnly = false
    @AppStorage(PerformanceMode.overrideKey) private var perfMode = "auto"
    @AppStorage(AudioOutputMode.key) private var audioOutput = AudioOutputMode.auto.rawValue
    @ObservedObject private var sourcePrefs = SourcePreferences.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.lg) {
                    Text(SXCopy.text("Settings", "Ajustes")).screenTitleStyle()
                    choiceRow(SXCopy.text("Interface language", "Idioma de la interfaz"),
                              [("auto", SXCopy.text("Automatic", "Automático")),
                               ("es-ES", "Español de España"), ("en", "English")],
                              selection: $interfaceLanguage)
                    profilesSection
                    accountSection
                    playbackSection
                    streamsSection
                    serverSection
                    appearanceSection
                    audioSubtitleSection
                    subtitleSection
                    aboutSection
                }
                .padding(.horizontal, Theme.Space.screenEdge)
                .padding(.vertical, Theme.Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.Palette.canvas.ignoresSafeArea())
        }
        // Track-language and subtitle-style edits belong to the ACTIVE profile: fold every
        // flat-key change back into it (the captureTheme pattern, RootTabView does the same for
        // the theme). The equality guard inside capturePlayback stops a profile switch's own
        // flat-key writes from echoing back as roster edits.
        .onChange(of: prefAudioLang) { StreamRanking.invalidateCaches(); ProfileStore.shared.capturePlayback() }
        .onChange(of: prefSubLang) { ProfileStore.shared.capturePlayback() }
        .onChange(of: prefForced) { ProfileStore.shared.capturePlayback() }
        .onChange(of: subFont) { ProfileStore.shared.capturePlayback() }
        .onChange(of: subSize) { ProfileStore.shared.capturePlayback() }
        .onChange(of: subColor) { ProfileStore.shared.capturePlayback() }
        .onChange(of: subBackground) { ProfileStore.shared.capturePlayback() }
        // Source-ranking taste is per-profile too: the toggle and the up/down reorder mutate
        // SourcePreferences.shared, so fold those into the active profile the same way.
        .onChange(of: sourcePrefs.useAddonOrder) { ProfileStore.shared.capturePlayback() }
        .onChange(of: sourcePrefs.typeOrder) { ProfileStore.shared.capturePlayback() }
        .task {
            // Live server monitor that NEVER gives up. The embedded server cold-starts well after
            // launch on a real Apple TV (node boots while the engine and sync are also busy), and
            // the old 24-second window could expire first, showing "Offline" until a relaunch.
            // Retries fast while offline, keeps the badge fresh once up; restarts on each visit.
            while !Task.isCancelled {
                if effectiveDirectLinksOnly {
                    serverOnline = nil
                    try? await Task.sleep(for: .seconds(12))
                    continue
                }
                let online = await StremioServer.isOnline()
                serverOnline = online
                try? await Task.sleep(for: .seconds(online ? 12 : 3))
            }
        }
    }

    // MARK: Profiles

    private var profilesSection: some View {
        section(SXCopy.text("Profiles", "Perfiles")) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.sm) {
                    ForEach(profiles.profiles) { profile in
                        Button {
                            editingProfile = profile
                        } label: {
                            HStack(spacing: 8) {
                                Text(profile.avatar)
                                Text(profile.name)
                                if profile.hasPin { Image(systemName: "lock.fill") }
                            }
                        }
                        .buttonStyle(ChipButtonStyle(selected: profile.id == profiles.activeID))
                    }
                    Button {
                        editingProfile = UserProfile(name: "", avatar: "🎬", accentID: theme.accentID)
                    } label: {
                        Label(SXCopy.text("Add Profile", "Añadir perfil"), systemImage: "plus")
                    }
                    .buttonStyle(ChipButtonStyle())
                    if profiles.profiles.count > 1 {
                        Button {
                            profiles.pickedThisLaunch = false   // re-presents the launch picker
                        } label: {
                            Label(SXCopy.text("Switch Profile", "Cambiar de perfil"), systemImage: "person.2.fill")
                        }
                        .buttonStyle(ChipButtonStyle())
                    }
                }
                .padding(.vertical, Theme.Space.xs / 2)
            }
            Text(SXCopy.text("Select a profile to edit it. Each profile keeps its own look, languages, PIN, and optionally its own Stremio account. A profile with a PIN asks for it before it can be edited.", "Elige un perfil para editarlo. Cada perfil guarda su aspecto, idiomas, PIN y, si quieres, su propia cuenta de Stremio. Si está protegido, se te pedirá el PIN."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textTertiary)
        }
        .fullScreenCover(item: $editingProfile) { profile in
            ProfileEditorView(original: profile)
        }
    }

    // MARK: Account

    @ViewBuilder private var accountSection: some View {
        section(SXCopy.text("Account", "Cuenta")) {
            if account.isSignedIn {
                HStack(spacing: Theme.Space.md) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 52)).foregroundStyle(Theme.Palette.accent)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(account.email ?? SXCopy.text("Signed in", "Sesión iniciada")).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
                        Text((SXCopy.spanish ? "\(account.addons.count) complementos · \(account.streamAddonBases.count) fuentes" : "\(account.addons.count) add-ons · \(account.streamAddonBases.count) stream sources"))
                            .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Spacer()
                    Button { account.signOut(); core.logOut() } label: {
                        Label(SXCopy.text("Log Out", "Cerrar sesión"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .buttonStyle(ChipButtonStyle(selected: true, accent: Theme.Palette.danger, accentText: Theme.Palette.danger))
                }
            } else {
                NavigationLink { LoginView(account: account) } label: {
                    Label(SXCopy.text("Sign in to your Stremio account", "Inicia sesión en tu cuenta de Stremio"), systemImage: "person.crop.circle")
                }
                .buttonStyle(PrimaryActionStyle())
            }
        }
    }

    // MARK: Playback

    private var playbackSection: some View {
        section(SXCopy.text("Playback", "Reproducción")) {
            if PlaybackSettings.directLinksOnlyForced {
                directLinksOnlyRow
                    .background(Theme.Palette.surface1,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            } else {
                Button { setDirectLinksOnly(!directLinksOnly) } label: {
                    directLinksOnlyRow
                }
                .buttonStyle(RowFocusStyle())
            }
            choiceRow(SXCopy.text("Audio output", "Salida de audio"), AudioOutputMode.allCases.map { ($0.rawValue, $0.label) }, selection: $audioOutput)
            Text(AudioOutputMode(rawValue: audioOutput)?.detail ?? "")
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var effectiveDirectLinksOnly: Bool {
        PlaybackSettings.directLinksOnly
    }

    private var directLinksOnlyRow: some View {
        HStack(alignment: .center, spacing: Theme.Space.lg) {
            VStack(alignment: .leading, spacing: 4) {
                Text(SXCopy.text("Direct Links Only", "Solo enlaces directos"))
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(PlaybackSettings.directLinksOnlyForced
                     ? SXCopy.text("This build does not bundle the torrent engine. Only direct and debrid links can play.", "Esta versión no incluye el motor de torrents. Solo admite enlaces directos y de servicios debrid.")
                     : SXCopy.text("Hide torrent and magnet sources. Only direct and debrid links will play.", "Oculta los torrents y los enlaces magnet. Solo se reproducirán enlaces directos y de servicios debrid."))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.md)
            if PlaybackSettings.directLinksOnlyForced {
                UnavailableBadge(text: SXCopy.text("Not bundled", "No incluido"))
            } else {
                TogglePill(isOn: effectiveDirectLinksOnly)
            }
        }
        .padding(Theme.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private func setDirectLinksOnly(_ value: Bool) {
        directLinksOnly = value
        #if !STREMIOX_NO_EMBEDDED_SERVER
        if !value, !ProcessInfo.processInfo.arguments.contains("-stremiox-no-server") {
            NodeServer.startIfNeeded()
        }
        #endif
    }

    // MARK: Streaming server

    private var serverSection: some View {
        section(SXCopy.text("Streaming Server", "Servidor de reproducción")) {
            HStack(spacing: Theme.Space.sm) {
                Circle().fill(serverColor).frame(width: 16, height: 16)
                Text(serverText).font(Theme.Typography.body).foregroundStyle(Theme.Palette.textPrimary)
                Spacer()
                Text(serverBadgeText)
                    .font(Theme.Typography.eyebrow).tracking(1)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Theme.Palette.surface3, in: Capsule())
                    .foregroundStyle(Theme.Palette.textSecondary)
            }

            if effectiveDirectLinksOnly {
                Text(PlaybackSettings.directLinksOnlyForced
                     ? SXCopy.text("This build does not bundle the streaming server.", "Esta versión no incluye el servidor de reproducción.")
                     : SXCopy.text("Direct Links Only is enabled, so torrent streaming and server configuration are inactive.", "La opción «Solo enlaces directos» desactiva los torrents y la configuración del servidor."))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(StremioServer.base)
                    .font(.system(size: 18, design: .monospaced)).foregroundStyle(Theme.Palette.textTertiary)
                // When the embedded server is unreachable, explain itself: node's run state and the
                // server's own last log lines, so a dead server is diagnosable from the couch.
                if serverOnline == false && !StremioServer.isCustom {
                    #if !STREMIOX_NO_EMBEDDED_SERVER
                    Text(NodeServer.statusDescription)
                        .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
                    ForEach(NodeServer.logTail(), id: \.self) { line in
                        Text(line).font(.system(size: 16, design: .monospaced))
                            .foregroundStyle(Theme.Palette.textTertiary).lineLimit(1)
                    }
                    #endif
                }
                // Apple TV has no user-facing force quit, and a dead embedded server can
                // only come back with a fresh process (node starts once per process).
                Button { showRestartConfirm = true } label: {
                    Label(SXCopy.text("Restart App", "Reiniciar la app"), systemImage: "arrow.clockwise.circle")
                }
                .buttonStyle(ChipButtonStyle())
                .confirmationDialog(SXCopy.text("Restart StremioX?", "¿Quieres reiniciar StremioX?"), isPresented: $showRestartConfirm, titleVisibility: .visible) {
                    Button(SXCopy.text("Quit Now", "Cerrar ahora"), role: .destructive) {
                        DiagnosticsLog.logSync("app", "user requested app restart from Settings")
                        exit(0)
                    }
                    Button(SXCopy.text("Cancel", "Cancelar"), role: .cancel) {}
                } message: {
                    Text(SXCopy.text("The app quits immediately. Open it again from the Home Screen; the streaming server restarts with it.", "La app se cerrará ahora. Vuelve a abrirla desde la pantalla de inicio para reiniciar también el servidor."))
                }
                NavigationLink {
                    ServerConfigView { Task { serverOnline = await StremioServer.isOnline() } }
                } label: {
                    Label(SXCopy.text("Configure server", "Configurar servidor"), systemImage: "server.rack")
                }
                .buttonStyle(PrimaryActionStyle())
            }
        }
    }

    private var serverColor: Color {
        if effectiveDirectLinksOnly { return Theme.Palette.textTertiary }
        switch serverOnline {
        case .some(true): return Color(.sRGB, red: 0.45, green: 0.72, blue: 0.42)
        case .some(false): return Theme.Palette.danger
        default: return Theme.Palette.accent
        }
    }
    private var serverText: String {
        if effectiveDirectLinksOnly { return SXCopy.text("Disabled by Direct Links Only", "Desactivado por «Solo enlaces directos»") }
        switch serverOnline { case .some(true): return SXCopy.text("Online", "Conectado"); case .some(false): return SXCopy.text("Offline", "Sin conexión"); default: return SXCopy.text("Checking…", "Comprobando…") }
    }
    private var serverBadgeText: String {
        if effectiveDirectLinksOnly {
            return PlaybackSettings.directLinksOnlyForced ? SXCopy.text("NOT BUNDLED", "NO INCLUIDO") : SXCopy.text("DISABLED", "DESACTIVADO")
        }
        return StremioServer.isCustom ? SXCopy.text("CUSTOM", "PERSONALIZADO") : SXCopy.text("EMBEDDED", "INTEGRADO")
    }

    // MARK: Appearance (accent + chrome)

    private var appearanceSection: some View {
        section(SXCopy.text("Appearance", "Aspecto")) {
            ThemeAccentPicker(selection: $theme.accentID).focusSection()
            ThemeBackgroundPicker(oled: $theme.oled).focusSection()
            Text(SXCopy.text("Accent recolors focus, selection, and progress across the app. OLED Black uses true black, best on AMOLED panels.", "El color de resaltado identifica el foco, la selección y el progreso. «Negro OLED» usa negro puro, ideal para pantallas AMOLED."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)

            Toggle(isOn: $forceSDRTonemap) {
                Text(SXCopy.text("Dolby Vision / HDR compatibility", "Compatibilidad con Dolby Vision y HDR")).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
            }
            .toggleStyle(.switch)
            .tint(Theme.Palette.accent)
            Text(SXCopy.text("Tone-maps HDR and Dolby Vision to SDR. Turn this on only if 4K Dolby Vision remuxes look washed out, green, or purple on your TV; most TVs should leave it off.", "Convierte HDR y Dolby Vision a SDR. Actívalo solo si los vídeos 4K Dolby Vision tienen colores apagados o tonos verdes o morados. En la mayoría de los televisores conviene dejarlo desactivado."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)

            stepperRow(SXCopy.text("App text size", "Tamaño del texto de la app"), value: theme.textScale,
                       range: ThemeManager.textScaleRange,
                       onMinus: { theme.adjustTextScale(-1) },
                       onPlus: { theme.adjustTextScale(1) })
            Text(SXCopy.text("Makes every screen's text larger or smaller. Changes apply instantly.", "Ajusta el tamaño del texto en todas las pantallas. El cambio es inmediato."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)

            choiceRow(SXCopy.text("Performance", "Rendimiento"), [("auto", SXCopy.text("Auto", "Automático")), ("full", SXCopy.text("Full", "Completo")), ("reduced", SXCopy.text("Reduced", "Reducido"))], selection: $perfMode)
            Text(SXCopy.text("Auto keeps the full experience on capable Apple TVs and switches to a lighter one on older models like the Apple TV HD. Reduced trims animations and shrinks playback buffers so the remote stays responsive on weak hardware. Restart the app after changing this.", "El modo automático adapta el rendimiento al modelo de Apple TV. El modo reducido limita las animaciones y el búfer para mejorar la respuesta del mando en modelos antiguos. Reinicia la app tras cambiarlo."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    // MARK: Stream source preferences

    private var streamsSection: some View {
        section(SXCopy.text("Streams", "Fuentes")) {
            Toggle(isOn: $sourcePrefs.useAddonOrder) {
                Text(SXCopy.text("Use add-on ranking order", "Respetar el orden de los complementos"))
                    .font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
            }
            .toggleStyle(.switch)
            .tint(Theme.Palette.accent)
            Text(SXCopy.text("When on, streams appear in the order your add-ons return them. Useful if you use a ranking add-on like AIOStreams. When off, the app's own ranking applies.", "Mantiene el orden que proporciona cada complemento, como AIOStreams. Si lo desactivas, StremioX ordenará las fuentes."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)

            if !sourcePrefs.useAddonOrder {
                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    Text(SXCopy.text("Source type priority", "Prioridad por tipo de fuente"))
                        .font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
                    ForEach(Array(sourcePrefs.typeOrder.enumerated()), id: \.element) { index, sourceType in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sourceType.label)
                                    .font(Theme.Typography.body).foregroundStyle(Theme.Palette.textPrimary)
                                Text(sourceType.detail)
                                    .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            HStack(spacing: 8) {
                                Button {
                                    sourcePrefs.moveType(at: index, direction: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                }
                                .buttonStyle(ChipButtonStyle(selected: false))
                                .opacity(index == 0 ? 0.3 : 1)
                                .disabled(index == 0)
                                Button {
                                    sourcePrefs.moveType(at: index, direction: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                }
                                .buttonStyle(ChipButtonStyle(selected: false))
                                .opacity(index == sourcePrefs.typeOrder.count - 1 ? 0.3 : 1)
                                .disabled(index == sourcePrefs.typeOrder.count - 1)
                            }
                        }
                        .padding(.vertical, Theme.Space.xs)
                    }
                }
                .focusSection()
                Text(SXCopy.text("Sources matching the top type are ranked first within each quality tier. Debrid and Usenet are always instant; Torrent streams require peer availability.", "En cada nivel de calidad se muestra primero el tipo elegido. Debrid y Usenet ofrecen acceso directo. Los torrents dependen de la disponibilidad de otros usuarios."))
                    .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: Audio & subtitle preferences

    private var audioSubtitleSection: some View {
        section(SXCopy.text("Audio & Subtitles", "Audio y subtítulos")) {
            choiceRow(SXCopy.text("Audio language", "Idioma del audio"), TrackPreferences.commonLanguages, selection: $prefAudioLang)
            choiceRow(SXCopy.text("Subtitle language", "Idioma de los subtítulos"), TrackPreferences.commonLanguages, selection: $prefSubLang)
            choiceRow(SXCopy.text("Subtitles", "Subtítulos"), TrackPreferences.ForcedPolicy.allCases.map { ($0.rawValue, $0.label) }, selection: $prefForced)
            Text(SXCopy.text("The player auto-picks these when a title starts. Forced shows only foreign-dialogue captions; Always shows full subtitles in your language. Foreign-language titles always get full subtitles so you can follow.", "El reproductor elige las pistas al empezar. «Solo forzados» muestra los diálogos en otros idiomas. «Siempre» muestra todos los subtítulos. Si el audio está en otro idioma, se muestran los subtítulos completos."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    // MARK: Subtitle style

    private var subtitleSection: some View {
        section(SXCopy.text("Subtitle Style", "Estilo de los subtítulos")) {
            choiceRow(SXCopy.text("Font", "Tipo de letra"), SubtitleStyle.fonts.map { ($0.id, $0.label) }, selection: $subFont)
            choiceRow(SXCopy.text("Size", "Tamaño"), SubtitleStyle.sizes.map { ($0.id, $0.label) }, selection: $subSize)
            stepperRow(SXCopy.text("Fine size", "Ajuste preciso del tamaño"), value: subSizeScale,
                       range: SubtitleStyle.sizeScaleRange,
                       onMinus: { adjustSubScale(-1) },
                       onPlus: { adjustSubScale(1) })
            choiceRow("Color", SubtitleStyle.colors.map { ($0.id, $0.label) }, selection: $subColor)
            choiceRow(SXCopy.text("Background", "Fondo"), SubtitleStyle.backgrounds.map { ($0.id, $0.label) }, selection: $subBackground)
            Text(SXCopy.text("Styles the built-in player's subtitles. Pick which subtitle track to show from the player while watching.", "Ajusta el aspecto de los subtítulos del reproductor integrado. Durante la reproducción puedes elegir la pista."))
                .font(Theme.Typography.label).foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private func choiceRow(_ label: String, _ options: [(id: String, label: String)],
                           selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(label).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.sm) {
                    ForEach(options, id: \.id) { opt in
                        Button { selection.wrappedValue = opt.id } label: { Text(opt.label) }
                            .buttonStyle(ChipButtonStyle(selected: selection.wrappedValue == opt.id))
                            .accessibilityAddTraits(selection.wrappedValue == opt.id ? .isSelected : [])
                    }
                }
            }
        }
        // Each row is its own focus section so Down moves between stacked rows (e.g. Size ->
        // Color -> Background) without first leveling onto the chip beneath the focused one.
        .focusSection()
    }

    private func adjustSubScale(_ direction: Int) {
        let next = subSizeScale + Double(direction) * SubtitleStyle.sizeScaleStep
        let clamped = min(max(next, SubtitleStyle.sizeScaleRange.lowerBound), SubtitleStyle.sizeScaleRange.upperBound)
        subSizeScale = (clamped * 100).rounded() / 100
        ProfileStore.shared.capturePlayback()
    }

    /// A label with minus / value / plus controls, for continuous settings (text and subtitle size).
    private func stepperRow(_ label: String, value: Double, range: ClosedRange<Double>,
                            onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(label).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
            HStack(spacing: Theme.Space.md) {
                Button(action: onMinus) { Image(systemName: "minus") }
                    .buttonStyle(ChipButtonStyle(selected: false))
                    .disabled(value <= range.lowerBound + 0.001)
                    .opacity(value <= range.lowerBound + 0.001 ? 0.3 : 1)
                Text("\(Int((value * 100).rounded()))%")
                    .font(Theme.Typography.body.monospacedDigit())
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(minWidth: 90)
                Button(action: onPlus) { Image(systemName: "plus") }
                    .buttonStyle(ChipButtonStyle(selected: false))
                    .disabled(value >= range.upperBound - 0.001)
                    .opacity(value >= range.upperBound - 0.001 ? 0.3 : 1)
            }
        }
        .focusSection()
    }

    // MARK: About

    private var aboutSection: some View {
        section(SXCopy.text("About", "Información")) {
            if let update = updates.available {
                VStack(alignment: .leading, spacing: 4) {
                    Label((SXCopy.spanish ? "Actualización disponible: \(update.name)" : "Update available: \(update.name)"), systemImage: "arrow.down.circle.fill")
                        .font(Theme.Typography.body.weight(.semibold))
                        .foregroundStyle(Theme.Palette.accent)
                    Text(SXCopy.text("Sideload the new IPA from the GitHub releases page, your sign-in and settings carry over.", "Instala el nuevo IPA desde la página de versiones de GitHub. Se conservarán la sesión y los ajustes."))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(.vertical, Theme.Space.xs)
            }
            infoRow(SXCopy.text("Version", "Versión"), appVersion)
            infoRow(SXCopy.text("Player", "Reproductor"), "libmpv · MPVKit")
            infoRow(SXCopy.text("Server", "Servidor"), SXCopy.text("Stremio streaming server (nodejs-mobile)", "Servidor de reproducción de Stremio (nodejs-mobile)"))
        }
        .task { updates.checkIfStale(maxAge: 30 * 60) }   // a Settings visit deserves a fresh answer
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }

    // MARK: Section chrome

    @ViewBuilder private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            Text(title).eyebrowStyle()
            content()
        }
        .padding(Theme.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.surface1, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        // tvOS focus is spatial: "Log Out" sits far right (after a Spacer) while the next focusable
        // views are left-aligned, outside the downward beam. Making each section a focus section lets
        // the engine redirect focus into it even when it's off the movement axis.
        .focusSection()
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.Palette.textPrimary)
            Spacer()
            Text(value).foregroundStyle(Theme.Palette.textSecondary)
        }
        .font(Theme.Typography.body)
    }
}

private struct TogglePill: View {
    let isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(isOn ? SXCopy.text("On", "Activado") : SXCopy.text("Off", "Desactivado"))
                .font(Theme.Typography.eyebrow)
                .tracking(1)
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Theme.Palette.accent.opacity(0.24) : Theme.Palette.surface3)
                    .frame(width: 64, height: 34)
                Circle()
                    .fill(isOn ? Theme.Palette.accent : Theme.Palette.textTertiary)
                    .frame(width: 24, height: 24)
                    .padding(.horizontal, 5)
            }
        }
        .foregroundStyle(isOn ? Theme.Palette.accent : Theme.Palette.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.Palette.surface2, in: Capsule(style: .continuous))
    }
}

private struct UnavailableBadge: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "lock.fill")
            .font(Theme.Typography.eyebrow)
            .tracking(1)
            .foregroundStyle(Theme.Palette.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.Palette.surface2, in: Capsule(style: .continuous))
    }
}

struct ThemeAccentPicker: View {
    @Binding var selection: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(SXCopy.text("Accent", "Color de resaltado")).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.md) {
                    ForEach(ThemeManager.accents) { opt in
                        Button { selection = opt.id } label: {
                            AccentCircle(color: opt.base, selected: selection == opt.id)
                        }
                        .buttonStyle(CardFocusStyle())
                    }
                }
                .padding(.horizontal, Theme.Space.sm)
                .padding(.vertical, Theme.Space.md)   // room for the focus halo on the swatches
            }
        }
    }
}

struct ThemeBackgroundPicker: View {
    @Binding var oled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(SXCopy.text("Background", "Fondo")).font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
            HStack(spacing: Theme.Space.sm) {
                Button(SXCopy.text("Warm", "Cálido")) { oled = false }
                    .buttonStyle(ChipButtonStyle(selected: !oled))
                Button(SXCopy.text("OLED Black", "Negro OLED")) { oled = true }
                    .buttonStyle(ChipButtonStyle(selected: oled))
            }
        }
    }
}

private struct AccentCircle: View {
    let color: Color
    let selected: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 58, height: 58)
            .overlay(Circle().strokeBorder(ringColor, lineWidth: ringWidth))
    }

    private var ringColor: Color {
        focused ? Theme.Palette.accentBright : Theme.Palette.textPrimary
    }

    private var ringWidth: CGFloat {
        focused || selected ? 5 : 0
    }
}
