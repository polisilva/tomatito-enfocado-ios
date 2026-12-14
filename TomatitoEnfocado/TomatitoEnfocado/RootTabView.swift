//
//  RootTabView.swift
//  TomatitoEnfocado
//
//  Navegación raíz por abas: Inicio / Pomodoros / Alarmas / Temporizadores / Ajustes
//  (especificación "13. Móvil").
//

import SwiftUI
import UIKit

/// Renderiza el emoji 🍅 real a una imagen de alta resolución para usarlo
/// como ícono de tabItem manteniendo su color — igual que en el mockup,
/// donde el tomate se ve igual (colorido) en todos lados, incluida la barra
/// de abas. Clave: el modo de render se fija en el UIImage con
/// withRenderingMode(.alwaysOriginal) — fijarlo con el modifier .renderingMode
/// de SwiftUI en el Image no sobrevive la conversión a UITabBarItem y el
/// ícono termina gris cuando la pestaña no está seleccionada.
private func tomatoTabIcon(pointSize: CGFloat = 27) -> Image {
    // El tamaño del renderer va en POINTS — UIGraphicsImageRenderer ya usa la
    // escala de pantalla (Retina) automáticamente para la nitidez, y así el
    // UIImage resultante declara su tamaño correctamente (27x27pt), no
    // gigante como pasaba al pre-multiplicar por la escala a mano.
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: pointSize, height: pointSize))
    let uiImage = renderer.image { _ in
        let font = UIFont.systemFont(ofSize: pointSize * 0.9)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let text = "🍅" as NSString
        let textSize = text.size(withAttributes: attributes)
        let origin = CGPoint(x: (pointSize - textSize.width) / 2, y: (pointSize - textSize.height) / 2)
        text.draw(at: origin, withAttributes: attributes)
    }
    return Image(uiImage: uiImage.withRenderingMode(.alwaysOriginal))
}

/// En iPad el contenido va en una columna centrada y legible, no estirado
/// de borde a borde. En iPhone (ancho < 720) no cambia nada.
private extension View {
    func readableColumn() -> some View {
        self.frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}

struct RootTabView: View {
    @State private var selectedTab: Int = {
        #if DEBUG
        // Solo desarrollo: `-tab N` abre directamente en esa pestaña (para capturas).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        #endif
        return 0
    }()
    @State private var showingTimer = false
    @AppStorage(InicioPrefs.estiloKey) private var estilo = InicioEstilo.clasico.rawValue
    @AppStorage(InicioPrefs.metaKey) private var meta = InicioPrefs.metaPorDefecto
    @EnvironmentObject private var activeTimer: ActiveTimerStore
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        TabView(selection: $selectedTab) {
            AhoraMismoView()
                .readableColumn()
                .tabItem {
                    Label {
                        Text("Inicio")
                    } icon: {
                        tomatoTabIcon()
                    }
                }
                .tag(0)

            PomodorosView()
                .readableColumn()
                .tabItem { Label("Pomodoros", systemImage: "timer") }
                .tag(1)

            AlarmasView()
                .readableColumn()
                .tabItem { Label("Alarmas", systemImage: "alarm") }
                .tag(2)

            TemporizadoresView(selectedTab: $selectedTab)
                .readableColumn()
                .tabItem { Label("Temporizadores", systemImage: "hourglass") }
                .tag(3)

            NavigationStack {
                AjustesView()
            }
            .readableColumn()
            .tabItem { Label("Ajustes", systemImage: "gearshape") }
            .tag(4)
        }
        .environment(\.abrirPomodoro, { showingTimer = true })
        .sheet(isPresented: $showingTimer) {
            PomodoroDetailSheet()
        }
        .task { await resyncLoop() }
        // Al abrir la app y cada vez que se cambia (en Inicio o en Ajustes).
        .task(id: "\(estilo) \(meta)") {
            await AjustesStore.shared.enviarInicio(estilo, meta: meta, client: session.client)
        }
        // Al darle ▶ a un pomodoro se abre la pantalla del contador. En Inicio clásico
        // no hace falta: el cartón grande ya está ahí.
        .onChange(of: activeTimer.openTimerRequest) { _, _ in
            if selectedTab != 0 || estilo == InicioEstilo.resumen.rawValue { showingTimer = true }
        }
    }

    /// La barra roja depende de saber si hay un pomodoro activo en cualquier
    /// pestaña. Inicio y Pomodoros ya se contrastan solas cada 15 s; aquí se
    /// cubren al abrir la app y las demás pestañas (Alarmas, Temporizadores, Ajustes).
    private func resyncLoop() async {
        while !Task.isCancelled {
            if selectedTab >= 2 || activeTimer.items.isEmpty {
                await activeTimer.resyncFromServer()
            }
            try? await Task.sleep(nanoseconds: 15_000_000_000)
        }
    }
}
