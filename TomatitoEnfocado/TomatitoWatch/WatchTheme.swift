//
//  WatchTheme.swift
//  TomatitoWatch
//
//  Colores de la web (03-tomatito-dashboard.php) sobre el fondo negro del
//  reloj: anillos, números grandes y tipografía redondeada.
//

import SwiftUI

extension Color {
    private init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// Rojo tomate de la web (#ff4d4d): marca, tiempo y todas las fases.
    static let tomate = Color(hex: 0xFF4D4D)
    /// Verde de la web (#2ecc71): completado, "En marcha", Reiniciar y avanzar de fase.
    static let exito = Color(hex: 0x2ECC71)
    /// Ámbar de la web (#f59e0b): pausado y Pausar/Reanudar.
    static let pausa = Color(hex: 0xF59E0B)
    /// Rojo del botón Detener de la web (#ef4444).
    static let detener = Color(hex: 0xEF4444)
    /// Rojo de "Cancelado" en el historial de la web (#e74c3c).
    static let cancelado = Color(hex: 0xE74C3C)
    /// Dorado de la estrella ⭐ del pomodoro principal en la web (#f5b942).
    static let principal = Color(hex: 0xF5B942)
}

/// Anillos concéntricos; progreso 0…1.
struct ActivityRings: View {
    struct Ring { var progress: Double; var color: Color }
    var rings: [Ring]
    var lineWidth: CGFloat = 12

    var body: some View {
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { index, ring in
                let inset = CGFloat(index) * (lineWidth + 2)
                Circle()
                    .stroke(ring.color.opacity(0.25), lineWidth: lineWidth)
                    .padding(inset)
                Circle()
                    .trim(from: 0, to: min(max(ring.progress, 0.001), 1))
                    .stroke(ring.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(inset)
            }
        }
        // El trazo se dibuja centrado en el borde: este margen evita que se corte.
        .padding(lineWidth / 2)
    }
}

/// Botón redondo de color; cada acción con el color de su botón en la web.
struct RoundControl: View {
    var systemName: String
    var color: Color
    /// Nombre del botón para VoiceOver, como el aria-label de la web.
    var label: String
    var size: CGFloat = 44
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.41, weight: .bold))
                .foregroundStyle(color)
                .frame(width: size, height: size)
                .background(color.opacity(0.25), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
