import SwiftData
import SwiftUI

/// Onboarding: setzen statt lesen.
///
/// Der Bestand erklärte das Konzept in vier Zeilen Prosa, bevor der Nutzer etwas gesehen hatte.
/// Hier setzt er seine echten Anker — **das Konzept erklärt sich dadurch, dass die Liste bei
/// vier aufhört**. Genau so begründet es der Entwurf.
///
/// Zwei Schritte: **erst die Anker, dann iCloud.** Wer die App zum ersten Mal öffnet, soll zuerst
/// erleben, was ein Anker ist, und nicht mit einer technischen Frage beginnen. Die Sync-Wahl
/// bleibt trotzdem vor den ersten Daten: die Titel stehen bis zum Ende nur im Speicher dieser
/// View und werden erst nach der iCloud-Frage angelegt. Hat der Nutzer iCloud gewählt, wartet
/// der Abschluss auf den Erstimport (`isAwaitingFirstSync`). Bringt der Bestand mit, verschwindet
/// das Onboarding von selbst, und die getippten Titel verfallen, statt neben den echten Ankern
/// eine zweite Garnitur anzulegen.
///
/// Wer Anchorit schon auf einem anderen Gerät nutzt, kommt mit „Ich nutze Anchorit schon“
/// ohne Eingabe direkt zur iCloud-Frage. Ist die Wahl schon getroffen (zweiter Durchlauf,
/// Testmodus), bleibt nur der Ankerschritt.
struct OnboardingView: View {
    let weekIntervalTitle: String
    /// Läuft der iCloud-Erstimport noch, könnte also Bestand nachliefern?
    ///
    /// Solange das gilt, wird **nicht** nach Ankern gefragt. Sonst legt ein neu installiertes
    /// Gerät vier frische Anker an, während der eigene Bestand noch unterwegs ist — und danach
    /// stehen acht in der Woche. Genau das war der gemeldete Fehler.
    var isAwaitingFirstSync = false
    /// Bis zu vier Titel in der Reihenfolge, in der sie eingegeben wurden.
    var onCreateAnchors: ([String]) -> Void
    /// Ohne Anker weiter. Muss es geben: ein Einrichtungsschritt, aus dem man nicht heraus
    /// kommt, ist eine Falle — und wer schon Daten hat, will hier gar nichts eingeben.
    var onSkip: () -> Void = {}

    private enum Step {
        /// Die Anker eintippen. Noch wird nichts gespeichert.
        case anchors
        /// Die iCloud-Frage, nur wenn sie noch nicht beantwortet ist.
        case cloudSync
        /// Nach der iCloud-Frage: auf den Erstimport warten, dann anlegen.
        case finishing
    }

    private static let anchorSlots = 4
    /// Wie lange auf den iCloud-Erstimport gewartet wird, bevor der Ankerschritt trotzdem kommt.
    private static let syncWaitLimit = 8.0

    @State private var step: Step = .anchors
    /// Fragt dieser Durchlauf nach iCloud? Einmal beim Erscheinen festgehalten, damit der
    /// Ankerschritt nach der Wahl nicht plötzlich anders heißt.
    @State private var asksCloudSync = !CloudSyncPreference.hasBeenChosen()
    @State private var titles = Array(repeating: "", count: Self.anchorSlots)
    @State private var isAwaitingFirstSyncOverridden = false
    @FocusState private var focusedSlot: Int?

    private var cleanTitles: [String] {
        titles
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Lesbare Spaltenbreite auf Mac und iPad; das iPhone ist ohnehin schmaler.
    private static let columnWidth: CGFloat = 560

    var body: some View {
        // Scrollend, mit der sichtbaren Höhe als Mindesthöhe: Der Spacer schiebt die Knöpfe
        // weiter nach unten, und passt der Inhalt nicht (kleines iPhone, große Schrift,
        // Tastatur), bleibt er erreichbar.
        //
        // Wichtiger noch auf dem Mac: Das Fenster nimmt seine Mindestgröße aus dem Inhalt
        // (`.contentMinSize`). Die vertikal fixierten Texte meldeten bei Breite null eine
        // riesige Höhe — das Fenster wurde endlos lang, die iCloud-Wahl lag unter dem
        // Bildschirmrand, und das Onboarding war eine Falle. Die ScrollView entkoppelt das.
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    switch step {
                    case .anchors:
                        anchorStep
                    case .cloudSync:
                        cloudSyncStep
                    case .finishing:
                        if isAwaitingFirstSync && !isAwaitingFirstSyncOverridden {
                            syncWaitStep
                        } else if cleanTitles.isEmpty {
                            anchorStep
                        } else {
                            ProgressView()
                                .padding(.top, AnkerSpacing.s6)
                                .onAppear(perform: commit)
                        }
                    }
                }
                .frame(maxWidth: Self.columnWidth, alignment: .topLeading)
                .padding(.horizontal, AnkerSpacing.s5)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Die Tastatur lag über „Weiter“, und weder Wischen noch Return schloss sie.
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AnkerColor.ground)
    }

    // MARK: - Schritt 2: iCloud

    private var cloudSyncStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepIndicator(activeIndex: 1)

            Text("Schritt 2 von 2")
                .ankerType(AnkerType.eyebrow)
                .foregroundStyle(AnkerColor.inkSecond)
                .padding(.top, AnkerSpacing.s5)
                .padding(.bottom, AnkerSpacing.s3)

            Text("Auf allen Geräten?")
                .ankerType(AnkerType.title2)
                .foregroundStyle(AnkerColor.ink)

            Text("Anchorit kann deine Wochen, Anker, Aufgaben und Notizen über deinen iCloud-Account zwischen iPhone, iPad und Mac gleich halten. Die Daten liegen in deiner privaten iCloud-Datenbank. Nur du kommst über deinen Apple-Account daran — der Entwickler von Anchorit nicht.")
                .ankerType(AnkerType.body)
                .foregroundStyle(AnkerColor.inkSecond)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, AnkerSpacing.s3)

            Spacer(minLength: AnkerSpacing.s5)

            Button("Mit iCloud synchronisieren") {
                CloudSyncPreference.set(true)
                AnkerStoreHolder.shared.enableCloudSyncNow()
                step = .finishing
            }
            .buttonStyle(AnkerButtonStyle.primaryBlock)

            Button("Nur auf diesem Gerät") {
                CloudSyncPreference.set(false)
                step = .finishing
            }
            .buttonStyle(AnkerButtonStyle.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, AnkerSpacing.s2)
            .accessibilityLabel("Ohne iCloud, nur auf diesem Gerät speichern")

            Text("Später jederzeit in den Einstellungen änderbar. Bis du wählst, bleibt alles auf diesem Gerät.")
                .ankerType(AnkerType.caption)
                .foregroundStyle(AnkerColor.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, AnkerSpacing.s3)

            // Zurück zu den Ankern; was dort eingegeben war, bleibt stehen.
            Button("Zurück") { step = .anchors }
                .buttonStyle(AnkerButtonStyle.quiet)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, AnkerSpacing.s2)
                .padding(.bottom, AnkerSpacing.s5)
                .accessibilityIdentifier("onboardingBack")
        }
    }

    // MARK: - Warten auf den Erstimport

    /// Statt der Ankerfrage: ein ehrlicher Zwischenschritt.
    ///
    /// Der Ausweg daneben ist Absicht. Ein Konto ohne Netz oder mit abgeschaltetem iCloud würde
    /// hier sonst dauerhaft hängen.
    private var syncWaitStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepIndicator(activeIndex: 1)

            Text("Schritt 2 von 2")
                .ankerType(AnkerType.eyebrow)
                .foregroundStyle(AnkerColor.inkSecond)
                .padding(.top, AnkerSpacing.s5)
                .padding(.bottom, AnkerSpacing.s3)

            Text("iCloud holt deine Wochen")
                .ankerType(AnkerType.title2)
                .foregroundStyle(AnkerColor.ink)

            Group {
                if cleanTitles.isEmpty {
                    Text("Auf diesem Gerät ist noch nichts gespeichert. Wenn du Anchorit schon benutzt, kommen deine Anker und Aufgaben gleich von selbst — dann brauchst du hier nichts einzugeben.")
                } else {
                    Text("Einen Moment. iCloud prüft, ob es auf deinen anderen Geräten schon Wochen gibt. Danach legt Anchorit deine Anker an.")
                }
            }
                .ankerType(AnkerType.body)
                .foregroundStyle(AnkerColor.inkSecond)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, AnkerSpacing.s3)

            ProgressView()
                .padding(.top, AnkerSpacing.s5)
                // Frist statt Dauerspinner: bleibt die Sync-Phase hängen — kein Netz, ein Konto
                // ohne iCloud-Freigabe — führt der Schritt von selbst weiter. Ohne das starrt
                // ein wirklich neuer Nutzer auf einen Fortschrittsbalken, der nie endet.
                .task {
                    try? await Task.sleep(for: .seconds(Self.syncWaitLimit))
                    isAwaitingFirstSyncOverridden = true
                }

            Spacer(minLength: AnkerSpacing.s5)

            Button("Trotzdem jetzt einrichten") {
                // Ausdrücklich: wer das drückt, hat auf diesem Gerät noch nie Daten gehabt oder
                // will nicht warten. Der Bestand wird beim Anlegen erneut geprüft.
                isAwaitingFirstSyncOverridden = true
            }
            .buttonStyle(AnkerButtonStyle.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("onboardingSkipWait")

            Button("Später einrichten", action: onSkip)
                .buttonStyle(AnkerButtonStyle.quiet)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, AnkerSpacing.s2)
                .padding(.bottom, AnkerSpacing.s5)
                .accessibilityIdentifier("onboardingSkip")
        }
    }

    // MARK: - Schritt 1: die Anker

    /// Vor der iCloud-Frage: Schritt 1 von 2. Danach (oder ohne Frage) nur noch die Woche.
    private var isFirstOfTwo: Bool { asksCloudSync && step == .anchors }

    private var anchorStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isFirstOfTwo {
                stepIndicator(activeIndex: 0)
            } else {
                Color.clear.frame(height: AnkerSpacing.s6 + AnkerBorder.heavy)
            }

            Group {
                if isFirstOfTwo {
                    Text("Schritt 1 von 2 · \(weekIntervalTitle)")
                } else {
                    Text(verbatim: weekIntervalTitle)
                }
            }
                .ankerType(AnkerType.eyebrow)
                .foregroundStyle(AnkerColor.inkSecond)
                .padding(.top, AnkerSpacing.s5)
                .padding(.bottom, AnkerSpacing.s3)

            Text("Was zählt diese Woche?")
                .ankerType(AnkerType.title2)
                .foregroundStyle(AnkerColor.ink)

            Text("Etwas, das diese Woche nicht untergehen soll, beruflich oder privat. Höchstens vier, damit es wirklich zählt.")
                .ankerType(AnkerType.body)
                .foregroundStyle(AnkerColor.inkSecond)
                .padding(.top, AnkerSpacing.s3)
                .padding(.bottom, AnkerSpacing.s5)

            AnkerRule(color: AnkerColor.ink)

            ForEach(0..<Self.anchorSlots, id: \.self) { slot in
                anchorField(slot)
                AnkerRule(weight: .row)
            }

            Spacer(minLength: AnkerSpacing.s5)

            Text("Zwei reichen für den Start. Der Rest kommt, wenn du ihn brauchst.")
                .ankerType(AnkerType.caption)
                .foregroundStyle(AnkerColor.inkSecond)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, AnkerSpacing.s3)

            Button(action: advance) {
                if isFirstOfTwo {
                    Text("Weiter")
                } else {
                    Text("Weiter · Woche aufteilen")
                }
            }
            .buttonStyle(AnkerButtonStyle.primaryBlock)
            .disabled(cleanTitles.isEmpty)
            .opacity(cleanTitles.isEmpty ? 0.45 : 1)
            .accessibilityIdentifier("onboardingCommit")

            if isFirstOfTwo {
                // Wer schon Daten hat, tippt hier nichts ein: direkt zur iCloud-Frage, danach
                // wartet der Abschluss auf den Import.
                Button("Ich nutze Anchorit schon") {
                    titles = Array(repeating: "", count: Self.anchorSlots)
                    step = .cloudSync
                }
                .buttonStyle(AnkerButtonStyle.quiet)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, AnkerSpacing.s2)
                .padding(.bottom, AnkerSpacing.s5)
                .accessibilityIdentifier("onboardingReturningUser")
            } else {
                Button("Später einrichten", action: onSkip)
                    .buttonStyle(AnkerButtonStyle.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, AnkerSpacing.s2)
                    .padding(.bottom, AnkerSpacing.s5)
                    .accessibilityIdentifier("onboardingSkip")
            }
        }
    }

    private func anchorField(_ slot: Int) -> some View {
        HStack(spacing: AnkerSpacing.s3) {
            Text(verbatim: String(slot + 1))
                .ankerType(AnkerType.numeric)
                .foregroundStyle(isFilled(slot) ? AnkerColor.ink : AnkerColor.inkTertiary)
                .frame(width: 20, alignment: .leading)

            TextField(placeholder(slot), text: $titles[slot])
                .textFieldStyle(.plain)
                .ankerType(AnkerType.subheadline)
                .foregroundStyle(AnkerColor.ink)
                .focused($focusedSlot, equals: slot)
                .onSubmit {
                    // Enter springt in das nächste Feld — vier Anker in einem Fluss eingeben.
                    // Auf einem leeren Feld schließt Enter die Tastatur, damit „Weiter“ frei wird.
                    focusedSlot = isFilled(slot) && slot + 1 < Self.anchorSlots ? slot + 1 : nil
                }
                .accessibilityIdentifier("anchorField.\(slot + 1)")
        }
        .padding(.vertical, AnkerSpacing.s4)
        .frame(minHeight: 52)
    }

    private func isFilled(_ slot: Int) -> Bool {
        !titles[slot].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Die Platzhalter erzählen dasselbe wie die Prosa, die hier stand — nur beim Tun.
    private func placeholder(_ slot: Int) -> String {
        switch slot {
        case 0: String(localized: "z. B. Präsentation am Donnerstag")
        case 1: String(localized: "z. B. Wieder laufen gehen")
        default: String(localized: "Optional")
        }
    }

    // MARK: - Bausteine

    private func stepIndicator(activeIndex: Int) -> some View {
        HStack(spacing: AnkerSpacing.s1) {
            ForEach(0..<2, id: \.self) { index in
                Rectangle()
                    .fill(index == activeIndex ? AnkerColor.accentMark : AnkerColor.neutral[300])
                    .frame(width: index == activeIndex ? 64 : 32, height: AnkerBorder.heavy)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, AnkerSpacing.s6)
        .accessibilityLabel("Schritt \(activeIndex + 1) von 2")
    }

    /// Vor der iCloud-Frage geht es zu ihr, sonst wird angelegt.
    private func advance() {
        if isFirstOfTwo {
            focusedSlot = nil
            step = .cloudSync
        } else {
            commit()
        }
    }

    private func commit() {
        let anchors = cleanTitles
        guard !anchors.isEmpty else { return }
        onCreateAnchors(anchors)
    }
}
