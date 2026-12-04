//
//  InicioResumen.swift
//  TomatitoEnfocado
//
//  Segunda vista de Inicio, inspirada en el Resumen de la app Fitness: un anillo
//  con el tiempo en foco de hoy y una meta diaria que elige el usuario.
//  La vista "Contador" (cartón rojo grande, igual que la web) sigue disponible y
//  se cambia desde el selector de Inicio o desde Ajustes.
//

import SwiftUI

enum InicioEstilo: String, CaseIterable {
    case clasico
    case resumen
}

enum InicioPrefs {
    static let estiloKey = "inicioEstilo"
    static let metaKey = "metaFocoMinutos"
    static let metaPorDefecto = 100
}

/// Meta diaria en Ajustes: se puede tocar el número y escribirlo, o usar − / +.
struct MetaDiariaRow: View {
    @Binding var meta: Int
    private let rango = 5...600

    @State private var texto = ""
    @FocusState private var editando: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text("Meta diaria:")
            // Al tocarlo se vacía para escribir directamente; el valor actual queda de guía.
            TextField(String(meta), text: $texto)
                .keyboardType(.numberPad)
                .focused($editando)
                .multilineTextAlignment(.center)
                .frame(width: 52)
                .padding(.vertical, 5)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Meta diaria en minutos")
            Text("min")
            Spacer()
            Stepper("Meta diaria", value: $meta, in: rango, step: 5)
                .labelsHidden()
        }
        .onAppear { texto = String(meta) }
        .onChange(of: texto) { _, nuevo in
            let digitos = String(nuevo.filter(\.isNumber).prefix(3))
            if digitos != nuevo {
                texto = digitos
            } else if let numero = Int(digitos), rango.contains(numero) {
                meta = numero
            }
        }
        .onChange(of: meta) { _, nuevo in
            if Int(texto) != nuevo { texto = String(nuevo) }
        }
        .onChange(of: editando) { _, activo in
            if activo {
                texto = ""
            } else {
                // Fuera de rango se ajusta al límite; vacío deja el valor anterior.
                meta = min(max(Int(texto) ?? meta, rango.lowerBound), rango.upperBound)
                texto = String(meta)
            }
        }
        // El teclado numérico no trae tecla de cierre.
        .toolbar {
            if editando {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { editando = false }
                }
            }
        }
    }
}

/// Anillo del foco de hoy: se cierra al llegar a la meta y el número sigue
/// subiendo si se supera.
struct FocoHoyCard: View {
    var minutos: Int
    var meta: Int

    private let red = Color(red: 0.95, green: 0.28, blue: 0.32)

    private var progress: Double {
        min(1, Double(minutos) / Double(max(1, meta)))
    }

    private var detalle: String {
        if minutos > meta { return "¡Meta superada! +\(minutos - meta) min" }
        if minutos == meta { return "¡Meta cumplida!" }
        return "Faltan \(meta - minutos) min"
    }

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle().stroke(red.opacity(0.18), lineWidth: 16)
                if progress > 0 {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(red, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.6), value: progress)
                }
                VStack(spacing: 0) {
                    Text("\(minutos)")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(red)
                    Text("MIN")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(red)
                }
            }
            .frame(width: 132, height: 132)

            VStack(alignment: .leading, spacing: 4) {
                Text("Tiempo en foco")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("\(minutos) de \(meta) min")
                    .font(.title3.weight(.semibold))
                Text(detalle)
                    .font(.footnote)
                    .foregroundStyle(minutos >= meta ? Color.green : Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tiempo en foco hoy: \(minutos) de \(meta) minutos. \(detalle)")
    }
}

/// Atajo para empezar el último pomodoro usado (o crear uno si aún no hay).
struct IniciarPomodoroRow: View {
    var pomodoro: Pomodoro?
    var esUltimo = true
    var onStart: (Pomodoro) -> Void
    var onCreate: () -> Void

    private let red = Color(red: 0.95, green: 0.28, blue: 0.32)

    var body: some View {
        HStack(spacing: 12) {
            if let pomodoro {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pomodoro.name).font(.subheadline.weight(.semibold))
                    Text("\(esUltimo ? "Último pomodoro" : "Tu pomodoro") · \(pomodoro.work) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { onStart(pomodoro) } label: {
                    Image(systemName: "play.fill")
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(red, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Iniciar \(pomodoro.name)")
            } else {
                Text("Aún no tienes pomodoros")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Crear pomodoro", action: onCreate)
                    .buttonStyle(.borderedProminent)
                    .tint(red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
