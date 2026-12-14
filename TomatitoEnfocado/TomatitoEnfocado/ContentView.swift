//
//  ContentView.swift
//  TomatitoEnfocado
//
//  Raíz del app: decide entre LoginView y RootTabView, y crea los tres
//  estados compartidos (@StateObject) que el resto de las pantallas leen
//  vía @EnvironmentObject.
//
//  El resto del código vive en archivos separados por responsabilidad:
//    KeychainHelper.swift, APIClient.swift, Models.swift — infraestructura
//    SessionStore.swift, ActiveTimerStore.swift, ActiveTemporizadoresStore.swift — estado
//    LoginView.swift, RootTabView.swift — navegación
//    MiCuentaView.swift, CreatePomodoroView.swift — pantalla "Mi cuenta"
//    AhoraMismoView.swift — pantalla "Ahora mismo"
//    AlarmasView.swift, AlarmaFormView.swift — pantalla "Alarmas"
//    TemporizadoresView.swift, CreateTemporizadorView.swift — pantalla "Temporizadores"
//

import SwiftUI

struct ContentView: View {
    @StateObject private var session = SessionStore()
    @StateObject private var activeTimer = ActiveTimerStore()
    @StateObject private var activeTemporizadores = ActiveTemporizadoresStore()
    @StateObject private var alarmScheduler = AlarmScheduler()
    @ObservedObject private var ajustes = AjustesStore.shared

    var body: some View {
        Group {
            if session.isLoggedIn {
                RootTabView()
            } else {
                LoginView()
            }
        }
        .environmentObject(session)
        .environmentObject(activeTimer)
        .environmentObject(activeTemporizadores)
        .environmentObject(alarmScheduler)
        // Tema de Ajustes; "auto" (nil) sigue el modo del dispositivo.
        .preferredColorScheme(ajustes.tema == "oscuro" ? .dark : (ajustes.tema == "claro" ? .light : nil))
        .onAppear {
            configureStores(loggedIn: session.isLoggedIn)
        }
        .onChange(of: session.isLoggedIn) { _, isLoggedIn in
            configureStores(loggedIn: isLoggedIn)
        }
        // Vigía de alarmas global: debe poder avisar sin importar qué aba esté abierta.
        // Se cierra con "Detener alarma" o cuando la detienen en la web o el reloj
        // (con .alert(item:) el aviso se quedaba abierto en ese caso).
        .alert(
            alarmScheduler.firing.map { "⏰ \($0.name)" } ?? "",
            isPresented: Binding(get: { alarmScheduler.firing != nil }, set: { _ in }),
            presenting: alarmScheduler.firing
        ) { firing in
            // Sin role: .destructive, que añade un botón "Cancelar" (la alarma seguiría sonando).
            Button("Detener alarma") { alarmScheduler.stopFiring(firing) }
        } message: { firing in
            Text(formatHora(firing.time))
        }
    }

    private func configureStores(loggedIn: Bool) {
        let client = loggedIn ? session.client : nil
        if loggedIn {
            NotificationManager.shared.requestAuthorization()
            if let client { Task { await AjustesStore.shared.load(client: client) } }
        } else {
            // Al cerrar sesión no deben seguir llegando avisos de la cuenta anterior.
            NotificationManager.shared.cancelAll(prefix: "")
        }
        activeTimer.configure(client: client)
        activeTemporizadores.configure(client: client)
        alarmScheduler.configure(client: client)
    }
}

#Preview {
    ContentView()
}
