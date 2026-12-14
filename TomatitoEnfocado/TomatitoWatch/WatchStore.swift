//
//  WatchStore.swift
//  TomatitoWatch
//
//  Estado del reloj: pomodoros, temporizadores y alarmas guardados (los mismos que
//  en la web y el iPhone) y los que están en marcha. El servidor es la fuente de verdad; el reloj cuenta en local entre
//  actualizaciones y, como la web, es quien pide la fase siguiente al llegar a
//  cero (el servidor no cambia de fase solo).
//

import Foundation
import UserNotifications
import WatchConnectivity
import WatchKit

struct WatchActive: Identifiable {
    let timerId: Int
    let pomodoroId: Int
    var name: String
    var phase: String
    var phaseLabel: String
    var remaining: Int
    var duration: Int
    var isPaused: Bool
    var cycle: Int
    var cyclesTotal: Int
    var workMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var autoStart: Bool
    var pauseOnEnd: Bool
    /// La fase llegó a cero y espera el toque en "¿Empezar Descanso?" / "¿Volver al Trabajo?".
    var awaitingAdvance = false
    /// El fin de esta fase ya se avisó y se atendió.
    var endHandled = false
    var id: Int { timerId }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return Double(remaining) / Double(duration)
    }

    /// Misma regla que la web (handlePhaseEnd): entre trabajo y descanso manda
    /// auto_start; al terminar el descanso largo, pause_on_end.
    var advancesByItself: Bool {
        phase == "long_break" ? !pauseOnEnd : autoStart
    }

    /// Fase que viene después de esta (para el color del botón).
    var nextPhase: String {
        switch phase {
        case "work": return cycle + 1 >= cyclesTotal ? "long_break" : "short_break"
        default: return "work"
        }
    }

    /// "1/4", como "Ciclo 1/4" en la web y el iPhone.
    var cycleLabel: String {
        "\(min(cycle + 1, cyclesTotal))/\(cyclesTotal)"
    }

    /// Duración total de la fase, como el "de 25:00" bajo el contador de la web.
    var totalLabel: String {
        String(format: "de %02d:%02d", max(0, duration) / 60, max(0, duration) % 60)
    }

    /// Mismos textos que el cartón del iPhone (ActivePomodoroItem.nextPhaseText).
    var nextPhaseText: String {
        switch phase {
        case "work":
            let isLong = nextPhase == "long_break"
            return "Siguiente: \(isLong ? longBreakMinutes : shortBreakMinutes) min \(isLong ? "descanso largo" : "descanso corto")"
        case "short_break":
            return "Siguiente: \(workMinutes) min trabajo"
        case "long_break":
            return "Siguiente: nueva repetición (\(workMinutes) min trabajo)"
        default:
            return ""
        }
    }
}

extension WatchActive {
    init(status: ActivePomodoroStatus) {
        self.init(
            timerId: status.timerId, pomodoroId: status.pomodoroId, name: status.name,
            phase: status.phase, phaseLabel: status.phaseLabel, remaining: status.remaining,
            duration: status.duration, isPaused: status.state == "paused",
            cycle: status.cycle, cyclesTotal: max(1, status.cyclesTotal),
            workMinutes: status.work ?? 25, shortBreakMinutes: status.shortBreak ?? 5,
            longBreakMinutes: status.longBreak ?? 15,
            autoStart: status.autoStart != 0, pauseOnEnd: status.pauseOnEnd != 0
        )
    }

    /// Recién iniciado con /start: empieza en el primer ciclo.
    init(started pomodoro: Pomodoro, timerId: Int, phase: String, duration: Int) {
        self.init(
            timerId: timerId, pomodoroId: pomodoro.id, name: pomodoro.name,
            phase: phase, phaseLabel: phase == "work" ? "Trabajo" : phase, remaining: duration,
            duration: duration, isPaused: false, cycle: 0, cyclesTotal: max(1, pomodoro.cycles),
            workMinutes: pomodoro.work, shortBreakMinutes: pomodoro.shortBreak,
            longBreakMinutes: pomodoro.longBreak,
            autoStart: pomodoro.autoStart != 0, pauseOnEnd: pomodoro.pauseOnEnd != 0
        )
    }
}

/// Respuesta de POST /pomodoros/{id}/start.
private struct StartResult: Decodable {
    @FlexibleInt var timerId: Int
    var phase: String
    @FlexibleInt var duration: Int
}

/// Respuesta de GET /principal: el pomodoro (o temporizador) destacado.
private struct PrincipalInfo: Decodable {
    struct Principal: Decodable {
        var kind: String
        @FlexibleInt var sourceId: Int
    }
    var data: Principal?
}

/// Lo que el reloj usa de GET /current: el último pomodoro iniciado hoy.
private struct CurrentInfo: Decodable {
    struct Last: Decodable {
        @FlexibleInt var id: Int
    }
    var lastToday: Last?
}

/// GET /temporizadores/dashboard. Con mode "running" trae los temporizadores en
/// marcha; si no, los últimos usados (que aquí no se muestran).
private struct TemporizadoresDashboard: Decodable {
    struct Entry: Decodable {
        @FlexibleOptionalInt var timerId: Int?
        var name: String?
        @FlexibleOptionalInt var remaining: Int?
        var state: String?
    }
    var mode: String?
    var data: [Entry]?
}

/// Lo que el reloj usa de GET /ajustes: el formato de hora, la pantalla de inicio y la meta.
private struct AjustesReloj: Decodable {
    var hora: String?
    /// "clasico" (Contador) o "resumen", lo elegido en el iPhone.
    var inicioEstilo: String?
    @FlexibleOptionalInt var metaFoco: Int?
}

/// Un temporizador en marcha (o en pausa).
struct WatchTemporizador: Identifiable {
    let timerId: Int
    var name: String
    var remaining: Int
    var isPaused: Bool
    var id: Int { timerId }
}

/// Una alarma de GET /alarmas/upcoming.
struct WatchAlarma: Decodable, Identifiable {
    @FlexibleInt var id: Int
    var name: String
    /// "HH:MM"
    var time: String
    @FlexibleOptionalInt var reminderMinutes: Int?
    /// Ya se detuvo hoy en otro dispositivo (web o iPhone).
    var detenida: Bool?
}

/// Una alarma sonando, hasta que alguien la detiene.
struct FiringAlarma: Identifiable {
    let alarmId: Int
    /// "id_fecha_hora": la misma clave que usan la web y el iPhone.
    let key: String
    let name: String
    let time: String
    var id: String { key }
}

@MainActor
final class WatchStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published var isLoggedIn = false
    @Published var pomodoros: [Pomodoro] = []
    @Published var active: [WatchActive] = []
    /// Temporizadores en marcha.
    @Published var temporizadores: [WatchTemporizador] = []
    /// Temporizadores guardados, los mismos que en la web y el iPhone.
    @Published var temporizadoresGuardados: [Temporizador] = []
    /// Todas las alarmas, activadas o no, como en la pestaña Alarmas del iPhone.
    @Published var alarmas: [Alarma] = []
    /// Las que suenan hoy (GET /alarmas/upcoming): el servidor ya mira los días.
    private var proximasAlarmas: [WatchAlarma] = []
    /// La alarma que está sonando; la tela muestra "Detener alarma".
    @Published var firingAlarma: FiringAlarma?
    /// Últimas sesiones de hoy, como "Historial de hoy" en el iPhone.
    @Published var historialHoy: [SesionHistorial] = []
    @Published var todayMinutes = 0
    /// Formato de hora de Ajustes ("24h" o "12h"), el mismo de la web y el iPhone.
    @Published private(set) var hora = UserDefaults.standard.string(forKey: "hora") ?? "24h"
    /// Pantalla de inicio elegida en el iPhone: con "Resumen" el reloj abre en el
    /// anillo de "Foco de hoy" y el contador pasa a la segunda página.
    @Published private(set) var inicioResumen = WatchStore.inicioResumenGuardado
    static var inicioResumenGuardado: Bool { UserDefaults.standard.string(forKey: "inicioEstilo") == "resumen" }
    /// Meta diaria de foco (min): la de Ajustes del iPhone, que llega con la
    /// sesión o en GET /ajustes. Mismo valor por defecto que en el iPhone (InicioPrefs).
    @Published var goalMinutes = 100
    @Published var errorMessage: String?
    @Published var isLoading = false
    /// El pomodoro destacado ⭐, guardado en el servidor (GET/POST /principal),
    /// el mismo que eligen la web y el iPhone.
    @Published private(set) var principalPomodoroId: Int?
    /// Último pomodoro iniciado hoy (`last_today` de /current), para "Reiniciar".
    @Published private(set) var lastTodayId: Int?

    /// El que va grande en "Ahora": el principal si sigue activo; si no, el más
    /// reciente (misma regla que la web y el iPhone).
    var featured: WatchActive? {
        if let principalPomodoroId, let match = active.first(where: { $0.pomodoroId == principalPomodoroId }) {
            return match
        }
        return active.first
    }

    var lastTodayPomodoro: Pomodoro? {
        pomodoros.first { $0.id == lastTodayId }
    }

    /// "07:30" → "7:30 AM" si en Ajustes se eligió 12h (como formatHora() del iPhone).
    func formatHora(_ hhmm: String) -> String {
        guard hora == "12h" else { return hhmm }
        let parts = hhmm.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]) else { return hhmm }
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(h12):\(parts[1]) \(hour >= 12 ? "PM" : "AM")"
    }

    /// Misma clave que la meta del iPhone (InicioPrefs.metaKey).
    private static let goalKey = "metaFocoMinutos"

    private static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private var client: APIClient?
    private var ticker: Timer?
    private var lastSync = Date.distantPast
    /// Evita pedir dos veces la fase siguiente (o reiniciar dos veces) el mismo timer.
    private var advancing: Set<Int> = []
    /// Pomodoros parados o completados desde aquí hace poco: una actualización
    /// que salió antes de pararlos no debe volver a ponerlos en pantalla.
    private var recienDetenidos: [Int: Date] = [:]
    /// Sube cada vez que se empieza o se reinicia un pomodoro desde aquí: una
    /// actualización pedida antes ya no vale para la lista de activos.
    private var versionActivos = 0
    /// Reinicios a medias (parado y todavía sin empezar de nuevo en el servidor).
    private var reiniciosEnCurso = 0
    /// Lo mismo para los temporizadores en marcha y para la lista de alarmas.
    private var versionTemporizadores = 0
    private var versionAlarmas = 0
    /// Temporizadores que ya llegaron a cero y se pararon desde aquí, para que
    /// una actualización que llegue antes que el /stop no los vuelva a poner.
    private var temporizadoresTerminados: Set<Int> = []
    /// Ocurrencias de alarma ya detenidas hoy, y cuándo puede volver a sonar
    /// cada una (cada reminder_minutes), igual que el vigía del iPhone.
    private var alarmasDetenidas: Set<String> = []
    private var alarmaProximoAviso: [String: Date] = [:]
    /// Vibraciones que quedan de la alarma que suena (una cada 4 s, 1 minuto).
    private var alarmaVibraciones = 0
    private var ticks = 0

    override init() {
        super.init()
        let savedGoal = UserDefaults.standard.integer(forKey: Self.goalKey)
        if savedGoal > 0 { goalMinutes = savedGoal }
        if let saved = KeychainHelper.load() {
            client = APIClient(baseURL: saved.baseURL, username: saved.username, appPassword: saved.appPassword)
            isLoggedIn = true
        }
        #if DEBUG
        // Solo simulador: allí el iPhone no ve el app del reloj como "instalado" y no
        // puede mandar la sesión; se usa la misma clave de desarrollo que el iPhone.
        if !isLoggedIn, !DevCredentials.username.isEmpty, !DevCredentials.appPassword.isEmpty {
            client = APIClient(baseURL: DevCredentials.baseURL, username: DevCredentials.username, appPassword: DevCredentials.appPassword)
            isLoggedIn = true
        }
        #endif
        // Aviso de fin de fase cuando la app no está en pantalla.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
        startTicker()
        Task {
            await refresh()
            #if DEBUG
            // Solo desarrollo: `-autostart` inicia el primer pomodoro para ver la pantalla
            // "Ahora"; `-autostart Nombre,Otro` inicia esos (uno de 1 min sirve para
            // probar el fin de fase; dos, para ver la lista de activos).
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-autostart"), active.isEmpty {
                let names = i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1].split(separator: ",").map(String.init) : []
                let chosen = names.isEmpty ? Array(pomodoros.prefix(1)) : names.compactMap { name in pomodoros.first { $0.name == name } }
                for pomodoro in chosen { await start(pomodoro) }
            }
            // `-autotemporizador Nombre` lanza ese temporizador (para ver "Temporizadores activos").
            if let i = args.firstIndex(of: "-autotemporizador"), i + 1 < args.count, temporizadores.isEmpty,
               let lista: [Temporizador] = try? await client?.request("temporizadores"),
               let elegido = lista.first(where: { $0.name == args[i + 1] }) {
                _ = try? await client?.requestRaw("temporizadores/\(elegido.id)/start", method: "POST")
                await refresh()
            }
            #endif
        }
    }

    // MARK: - Sesión (llega desde el iPhone)

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.apply(context) }
    }

    private func apply(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        guardarMeta(context[Self.goalKey] as? Int)
        if let baseURL = context["baseURL"] as? String,
           let username = context["username"] as? String,
           let password = context["appPassword"] as? String,
           !username.isEmpty, !password.isEmpty {
            KeychainHelper.save(username: username, appPassword: password, baseURL: baseURL)
            client = APIClient(baseURL: baseURL, username: username, appPassword: password)
            isLoggedIn = true
            Task { await refresh() }
        } else {
            // El iPhone cerró sesión.
            KeychainHelper.clear()
            client = nil
            isLoggedIn = false
            pomodoros = []
            active = []
            temporizadores = []
            temporizadoresGuardados = []
            alarmas = []
            proximasAlarmas = []
            firingAlarma = nil
            historialHoy = []
            syncNotifications()
        }
    }

    // MARK: - Datos

    func refresh() async {
        guard let client else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        let version = versionActivos
        let versionTemp = versionTemporizadores
        do {
            // Primero lo que está en marcha, para que se vea cuanto antes; después las listas.
            async let activeRequest: [ActivePomodoroStatus] = client.request("pomodoros/active")
            async let proximasRequest: [WatchAlarma]? = try? await client.request("alarmas/upcoming")
            async let principalRequest: PrincipalInfo? = try? await client.requestFull("principal")
            async let currentRequest: CurrentInfo? = try? await client.requestFull("current")
            async let temporizadoresRequest: TemporizadoresDashboard? = try? await client.requestFull("temporizadores/dashboard")
            async let ajustesRequest: AjustesReloj? = try? await client.request("ajustes")
            let status = try await activeRequest
            // Con un reinicio a medias el servidor no tiene ninguno en marcha: sin esto
            // se veía "Sin pomodoro activo" unos segundos. Al terminar se vuelve a pedir.
            if version == versionActivos && reiniciosEnCurso == 0 {
                let previous = Dictionary(active.map { ($0.timerId, $0) }, uniquingKeysWith: { first, _ in first })
                recienDetenidos = recienDetenidos.filter { Date().timeIntervalSince($0.value) < 30 }
                active = status.filter { recienDetenidos[$0.timerId] == nil }.map { status in
                    var item = WatchActive(status: status)
                    // Mientras la fase siga en cero se conserva lo ya hecho con ella
                    // (aviso, espera del toque), para no repetirlo en cada actualización.
                    if let old = previous[item.timerId], old.phase == item.phase, item.remaining == 0 {
                        item.awaitingAdvance = old.awaitingAdvance
                        item.endHandled = old.endHandled
                    }
                    return item
                }
            }
            if let upcoming = await proximasRequest {
                proximasAlarmas = upcoming
                checkAlarmas()
            }
            if let dashboard = await temporizadoresRequest, versionTemp == versionTemporizadores {
                let running = dashboard.mode == "running" ? (dashboard.data ?? []) : []
                temporizadores = running.compactMap { entry in
                    guard let timerId = entry.timerId, !temporizadoresTerminados.contains(timerId) else { return nil }
                    return WatchTemporizador(timerId: timerId, name: entry.name ?? "", remaining: entry.remaining ?? 0, isPaused: entry.state == "paused")
                }
            }
            if let principal = await principalRequest {
                principalPomodoroId = principal.data?.kind == "pomodoro" ? principal.data?.sourceId : nil
            }
            if let current = await currentRequest {
                lastTodayId = current.lastToday?.id
            }
            if let ajustes = await ajustesRequest { aplicarAjustes(ajustes) }
            syncNotifications()
            try await refreshListas(client)
            lastSync = Date()
        } catch {
            errorMessage = Self.mensajeError(error)
            NSLog("TomatitoWatch refresh error: \(error.localizedDescription)")
        }
    }

    /// Las listas guardadas y el historial: lo que se crea, cambia o borra en la web
    /// o en el iPhone aparece aquí en la siguiente actualización (cada 15 s).
    private func refreshListas(_ client: APIClient) async throws {
        let version = versionAlarmas
        let day = Self.isoDay.string(from: Date())
        async let pomodorosRequest: [Pomodoro] = client.request("pomodoros")
        async let temporizadoresRequest: [Temporizador] = client.request("temporizadores")
        async let alarmasRequest: [Alarma] = client.request("alarmas")
        // Las 4 últimas sesiones de hoy, como el "Historial de hoy" del iPhone.
        async let todayRequest: HistorialPage? = try? await client.requestFull("history-sesiones?date_from=\(day)&date_to=\(day)&per_page=4")
        pomodoros = try await pomodorosRequest
        temporizadoresGuardados = try await temporizadoresRequest
        let todas = try await alarmasRequest
        // Si mientras tanto se activó o desactivó una desde aquí, esta respuesta ya es vieja.
        if version == versionAlarmas { alarmas = todas }
        if let today = await todayRequest {
            todayMinutes = today.summary.minutos
            historialHoy = today.data
        }
    }

    private func guardarMeta(_ goal: Int?) {
        guard let goal, goal > 0, goal != goalMinutes else { return }
        goalMinutes = goal
        UserDefaults.standard.set(goal, forKey: Self.goalKey)
    }

    /// Se guardan para abrir ya con ellos la próxima vez, antes de que responda la red.
    private func aplicarAjustes(_ ajustes: AjustesReloj) {
        if let nueva = ajustes.hora, nueva != hora {
            hora = nueva
            UserDefaults.standard.set(nueva, forKey: "hora")
        }
        if let estilo = ajustes.inicioEstilo, (estilo == "resumen") != inicioResumen {
            UserDefaults.standard.set(estilo, forKey: "inicioEstilo")
            inicioResumen = estilo == "resumen"
        }
        guardarMeta(ajustes.metaFoco)
    }

    /// Los errores de red los escribe el sistema en el idioma del reloj, no en
    /// el de la app: aquí salen siempre en español, con las palabras de la web
    /// ("Error de conexión"). Los de APIError ya vienen en español.
    static func mensajeError(_ error: Error) -> String {
        guard let urlError = error as? URLError else { return error.localizedDescription }
        switch urlError.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return "Error de conexión: sin internet."
        case .timedOut:
            return "Error de conexión: el servidor no responde."
        case .cancelled:
            return "Conexión cancelada."
        default:
            return "Error de conexión con el servidor."
        }
    }

    private func startTicker() {
        // El Timer corre en el hilo principal; MainActor.assumeIsolated evita
        // capturar `self` dentro de un Task concurrente.
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        for index in active.indices where !active[index].isPaused && active[index].remaining > 0 {
            active[index].remaining -= 1
        }
        for item in active where item.remaining == 0 && !item.isPaused && !item.endHandled {
            phaseEnded(item)
        }
        for index in temporizadores.indices where !temporizadores[index].isPaused && temporizadores[index].remaining > 0 {
            temporizadores[index].remaining -= 1
        }
        for item in temporizadores where item.remaining == 0 && !item.isPaused {
            temporizadorTerminado(item)
        }
        ticks += 1
        if firingAlarma != nil, alarmaVibraciones > 0, ticks % 4 == 0 {
            alarmaVibraciones -= 1
            WKInterfaceDevice.current().play(.notification)
        }
        // Cada 15 s se corrige con el servidor (fase nueva, parado desde otro lado…).
        if Date().timeIntervalSince(lastSync) > 15 {
            lastSync = Date()
            Task { await refresh() }
        }
    }

    /// Fin de fase, como en la web: vibra y, si el pomodoro avanza solo, pide la
    /// fase siguiente; si no, deja el botón para que el usuario decida.
    private func phaseEnded(_ item: WatchActive) {
        guard let index = active.firstIndex(where: { $0.timerId == item.timerId }) else { return }
        active[index].endHandled = true
        WKInterfaceDevice.current().play(.notification)
        if item.advancesByItself {
            Task { await advancePhase(item) }
        } else {
            active[index].awaitingAdvance = true
        }
    }

    // MARK: - Acciones

    func start(_ pomodoro: Pomodoro) async {
        guard let client else { return }
        // Se muestra al instante con lo que responde /start; la lista completa
        // se corrige en segundo plano.
        if let result: StartResult = try? await client.request("pomodoros/\(pomodoro.id)/start", method: "POST") {
            versionActivos += 1
            active.insert(WatchActive(started: pomodoro, timerId: result.timerId, phase: result.phase, duration: result.duration), at: 0)
            syncNotifications()
        }
        Task { await refresh() }
    }

    /// Como el ↻ "Reiniciar" de la web y el iPhone: para el pomodoro y lo vuelve
    /// a empezar desde el principio (trabajo, ciclo 1), sin tocar los demás.
    func restart(_ item: WatchActive) async {
        guard let client, advancing.insert(item.timerId).inserted else { return }
        defer { advancing.remove(item.timerId) }
        recienDetenidos[item.timerId] = Date()
        reiniciosEnCurso += 1
        _ = try? await client.requestRaw("pomodoros/\(item.pomodoroId)/stop", method: "POST")
        let result: StartResult? = try? await client.request("pomodoros/\(item.pomodoroId)/start", method: "POST")
        reiniciosEnCurso -= 1
        versionActivos += 1
        if let result, let index = active.firstIndex(where: { $0.timerId == item.timerId }) {
            active[index] = WatchActive(
                timerId: result.timerId, pomodoroId: item.pomodoroId, name: item.name,
                phase: result.phase, phaseLabel: result.phase == "work" ? "Trabajo" : result.phase,
                remaining: result.duration, duration: result.duration, isPaused: false,
                cycle: 0, cyclesTotal: item.cyclesTotal, workMinutes: item.workMinutes,
                shortBreakMinutes: item.shortBreakMinutes, longBreakMinutes: item.longBreakMinutes,
                autoStart: item.autoStart, pauseOnEnd: item.pauseOnEnd
            )
        }
        syncNotifications()
        await refresh()
    }

    /// Elige el pomodoro que va grande en "Ahora". Se guarda en el servidor,
    /// como la ⭐ de la web y del iPhone.
    func setPrincipal(_ item: WatchActive) async {
        guard let client else { return }
        principalPomodoroId = item.pomodoroId
        _ = try? await client.requestRaw("principal", method: "POST", body: ["kind": "pomodoro", "source_id": item.pomodoroId])
    }

    func stop(_ item: WatchActive) async {
        guard let client else { return }
        recienDetenidos[item.timerId] = Date()
        active.removeAll { $0.timerId == item.timerId }
        syncNotifications()
        _ = try? await client.requestRaw("pomodoros/\(item.pomodoroId)/stop", method: "POST")
        await refresh()
    }

    func togglePause(_ item: WatchActive) async {
        guard let client else { return }
        let path = item.isPaused ? "resume" : "pause"
        _ = try? await client.requestRaw("pomodoros/\(item.pomodoroId)/\(path)", method: "POST")
        await refresh()
    }

    /// Pide la fase siguiente o, si era la última, completa el pomodoro (como
    /// runAdvancePhase() y completePomodoro() en la web).
    func advancePhase(_ item: WatchActive) async {
        guard let client, advancing.insert(item.timerId).inserted else { return }
        defer { advancing.remove(item.timerId) }

        // El servidor no impide avanzar dos veces: si la web o el iPhone ya
        // cambiaron de fase, se toma su estado en vez de saltarse una fase.
        if let status: [ActivePomodoroStatus] = try? await client.request("pomodoros/active") {
            let current = status.first { $0.timerId == item.timerId }
            if current == nil || current?.phase != item.phase || (current?.remaining ?? 0) > 0 {
                await refresh()
                // El reloj cuenta por su cuenta y puede ir un segundo por delante del
                // servidor: si este aún decía "falta 1 s" y ahora la fase sigue en cero,
                // se vuelve a intentar enseguida. Si no, se quedaba para siempre en
                // "Avanzando de fase…" (el fin de fase ya constaba como atendido).
                if let again = active.first(where: { $0.timerId == item.timerId }),
                   again.phase == item.phase, again.remaining == 0, !again.isPaused {
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        await self.advancePhase(again)
                    }
                }
                return
            }
        }

        struct AdvanceResult: Decodable {
            var isFinal: Bool
            var phase: String?
            var phaseLabel: String?
            @FlexibleOptionalInt var duration: Int?
            @FlexibleOptionalInt var cycle: Int?
            @FlexibleOptionalInt var cyclesTotal: Int?
        }
        do {
            let result: AdvanceResult = try await client.request("pomodoros/\(item.pomodoroId)/advance-phase", method: "POST")
            if result.isFinal {
                _ = try? await client.requestRaw("complete?timer_id=\(item.timerId)", method: "POST")
                recienDetenidos[item.timerId] = Date()
                active.removeAll { $0.timerId == item.timerId }
                WKInterfaceDevice.current().play(.success)
            } else if let index = active.firstIndex(where: { $0.timerId == item.timerId }) {
                active[index].phase = result.phase ?? active[index].phase
                active[index].phaseLabel = result.phaseLabel ?? active[index].phaseLabel
                active[index].duration = result.duration ?? active[index].duration
                active[index].remaining = result.duration ?? 0
                active[index].cycle = result.cycle ?? active[index].cycle
                active[index].cyclesTotal = result.cyclesTotal.map { max(1, $0) } ?? active[index].cyclesTotal
                active[index].isPaused = false
                active[index].awaitingAdvance = false
                active[index].endHandled = false
            }
            syncNotifications()
        } catch {
            // Sin conexión, por ejemplo: queda el botón para intentarlo a mano.
            if let index = active.firstIndex(where: { $0.timerId == item.timerId }) {
                active[index].awaitingAdvance = true
            }
            NSLog("TomatitoWatch advance-phase error: \(error.localizedDescription)")
        }
        await refresh()
    }

    // MARK: - Temporizadores

    /// Lanza un temporizador guardado, como el ▶ de la web y el iPhone. Pueden
    /// correr varios a la vez, también el mismo.
    func start(_ temporizador: Temporizador) async {
        guard let client else { return }
        do {
            struct Lanzado: Decodable {
                @FlexibleInt var timerId: Int
                @FlexibleInt var duration: Int
            }
            // Esta respuesta viene "suelta", sin "data".
            let json = try await client.requestRaw("temporizadores/\(temporizador.id)/start", method: "POST")
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let lanzado = try decoder.decode(Lanzado.self, from: JSONSerialization.data(withJSONObject: json))
            versionTemporizadores += 1
            temporizadores.insert(WatchTemporizador(timerId: lanzado.timerId, name: temporizador.name, remaining: lanzado.duration, isPaused: false), at: 0)
            syncNotifications()
            await refresh()
        } catch {
            errorMessage = Self.mensajeError(error)
        }
    }

    func togglePause(_ item: WatchTemporizador) async {
        guard let client else { return }
        let path = item.isPaused ? "resume" : "pause"
        _ = try? await client.requestRaw("temporizadores/\(item.timerId)/\(path)", method: "POST")
        await refresh()
    }

    /// Como el ↻ de la web: el mismo temporizador vuelve a su duración original.
    func restart(_ item: WatchTemporizador) async {
        guard let client else { return }
        _ = try? await client.requestRaw("temporizadores/\(item.timerId)/restart", method: "POST")
        await refresh()
    }

    func stop(_ item: WatchTemporizador) async {
        guard let client else { return }
        temporizadoresTerminados.insert(item.timerId)
        temporizadores.removeAll { $0.timerId == item.timerId }
        syncNotifications()
        _ = try? await client.requestRaw("temporizadores/\(item.timerId)/stop", method: "POST")
        await refresh()
    }

    /// Llegó a cero, como en la web: avisa una vez, sale de la lista y se para
    /// en el servidor (si no, se queda "en marcha" para siempre).
    private func temporizadorTerminado(_ item: WatchTemporizador) {
        guard temporizadoresTerminados.insert(item.timerId).inserted else { return }
        temporizadores.removeAll { $0.timerId == item.timerId }
        WKInterfaceDevice.current().play(.notification)
        Task { _ = try? await client?.requestRaw("temporizadores/\(item.timerId)/stop", method: "POST") }
    }

    // MARK: - Alarmas

    /// Mismo vigía que el iPhone (AlarmScheduler) y la web: si la hora de una
    /// alarma ya pasó hoy y nadie la detuvo, suena, y vuelve a sonar cada
    /// reminder_minutes hasta que se detenga aquí o en otro dispositivo.
    private func checkAlarmas() {
        let now = Date()
        let calendar = Calendar.current
        let nowMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let todayKey = Self.isoDay.string(from: now)

        for alarma in proximasAlarmas {
            let parts = alarma.time.split(separator: ":")
            guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { continue }
            let key = "\(alarma.id)_\(todayKey)_\(alarma.time)"

            // La detuvieron en otro dispositivo: se cierra el aviso aquí también.
            if alarma.detenida == true {
                alarmasDetenidas.insert(key)
                alarmaProximoAviso.removeValue(forKey: key)
                if firingAlarma?.key == key {
                    firingAlarma = nil
                    checkAlarmasEnseguida()
                    return
                }
                continue
            }
            guard nowMinutes >= hour * 60 + minute, !alarmasDetenidas.contains(key) else { continue }
            if let next = alarmaProximoAviso[key], now < next { continue }
            // Dos a la misma hora: de una en una. La otra suena al detener esta.
            if let sonando = firingAlarma, sonando.key != key { continue }

            alarmaProximoAviso[key] = now.addingTimeInterval(TimeInterval(max(1, alarma.reminderMinutes ?? 5) * 60))
            firingAlarma = FiringAlarma(alarmId: alarma.id, key: key, name: alarma.name, time: alarma.time)
            alarmaVibraciones = 15
            WKInterfaceDevice.current().play(.notification)
        }
    }

    /// Activa o desactiva una alarma, como el interruptor de la web y el iPhone.
    func toggle(_ alarma: Alarma) async {
        guard let client else { return }
        cambiarEstado(alarma.id, activa: !alarma.isOn)
        do {
            try await client.requestRaw("alarmas/\(alarma.id)/toggle", method: "POST")
            versionAlarmas += 1
            await refresh()
        } catch {
            cambiarEstado(alarma.id, activa: alarma.isOn)
            errorMessage = Self.mensajeError(error)
        }
    }

    private func cambiarEstado(_ id: Int, activa: Bool) {
        versionAlarmas += 1
        guard let index = alarmas.firstIndex(where: { $0.id == id }) else { return }
        alarmas[index].isActive = activa ? 1 : 0
    }

    /// "Detener alarma": se calla aquí y se avisa al servidor, para que la web
    /// y el iPhone también la detengan.
    func detenerAlarma(_ alarma: FiringAlarma) {
        alarmasDetenidas.insert(alarma.key)
        alarmaProximoAviso.removeValue(forKey: alarma.key)
        alarmaVibraciones = 0
        if firingAlarma?.key == alarma.key { firingAlarma = nil }
        checkAlarmasEnseguida()
        Task {
            _ = try? await client?.requestRaw("alarmas/\(alarma.alarmId)/detener", method: "POST")
            // Si era "Sin repetición", el servidor la quita: que desaparezca ya de la lista.
            versionAlarmas += 1
            await refresh()
        }
    }

    /// Por si hay otra esperando su turno. Con un momento de por medio: si se
    /// cambiara una por otra de golpe, el aviso se quedaría con el nombre anterior.
    private func checkAlarmasEnseguida() {
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            checkAlarmas()
        }
    }

    // MARK: - Avisos

    /// Programa el aviso de fin de cada pomodoro y temporizador en marcha, para
    /// cuando la app no está en pantalla (con la app abierta ya vibra el reloj).
    /// Mismos identificadores y textos que el iPhone.
    private func syncNotifications() {
        let center = UNUserNotificationCenter.current()
        let avisos: [(id: String, title: String, body: String, seconds: Int)] =
            active.filter { !$0.isPaused && $0.remaining > 0 }.map {
                ("pomodoro-\($0.timerId)", "🍅 \($0.name)", notificationBody($0), $0.remaining)
            }
            + temporizadores.filter { !$0.isPaused && $0.remaining > 0 }.map {
                ("temporizador-\($0.timerId)", "⏳ \($0.name)", "¡Tiempo terminado!", $0.remaining)
            }
        let ids = Set(avisos.map(\.id))

        center.getPendingNotificationRequests { requests in
            let stale = requests.map(\.identifier).filter {
                ($0.hasPrefix("pomodoro-") || $0.hasPrefix("temporizador-")) && !ids.contains($0)
            }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        // Con el mismo identificador, el aviso nuevo sustituye al anterior.
        for aviso in avisos {
            let content = UNMutableNotificationContent()
            content.title = aviso.title
            content.body = aviso.body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(aviso.seconds), repeats: false)
            center.add(UNNotificationRequest(identifier: aviso.id, content: content, trigger: trigger))
        }
    }

    private func notificationBody(_ item: WatchActive) -> String {
        switch item.phase {
        case "work":
            return "¡Trabajo terminado! \(item.nextPhaseText)"
        case "short_break":
            return "Descanso terminado. ¡Vuelve al trabajo!"
        default:
            return "Descanso largo terminado."
        }
    }
}
