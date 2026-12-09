//
//  WatchBridge.swift
//  TomatitoEnfocado
//
//  Envía la sesión (servidor + usuario + clave de aplicación) al Apple Watch
//  con WatchConnectivity, para que el reloj no pida iniciar sesión otra vez.
//  Con ella va la meta diaria de foco de Ajustes, para el anillo del reloj.
//

import Foundation
import WatchConnectivity

final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    private var pending: [String: Any]?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Manda la sesión actual; con valores vacíos el reloj cierra sesión.
    func send(baseURL: String, username: String, appPassword: String) {
        let context: [String: Any] = ["baseURL": baseURL, "username": username, "appPassword": appPassword]
        pending = context
        push()
    }

    /// La meta diaria cambió en Ajustes: el reloj la usa en su anillo de "Hoy".
    func metaChanged() {
        push()
    }

    private func push() {
        guard WCSession.isSupported(), var context = pending else { return }
        // La meta viaja con la sesión: el reloj solo guarda el último contexto recibido.
        let meta = UserDefaults.standard.integer(forKey: InicioPrefs.metaKey)
        context[InicioPrefs.metaKey] = meta > 0 ? meta : InicioPrefs.metaPorDefecto
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired else { return }
        do {
            try session.updateApplicationContext(context)
        } catch {
            NSLog("WatchBridge: no se pudo enviar la sesión al reloj: \(error.localizedDescription)")
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        push()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        push()
    }
}
