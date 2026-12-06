import Messages
import SwiftUI
import UIKit

/// Builds the custom iMessage bubble (`MSMessageTemplateLayout`) shared by LiftLog's in-app
/// iMessage composer and the `LiftLogMessages` drawer extension (#60).
enum ProgramMessage {
    static func renderImage(for program: SharedProgram) -> UIImage? {
        let renderer = ImageRenderer(content: ProgramBubbleCard(program: program))
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }

    static func make(for program: SharedProgram, session: MSSession? = nil) throws -> MSMessage {
        let url = try program.messageURL()
        let message = session.map(MSMessage.init(session:)) ?? MSMessage()
        message.url = url
        message.summaryText = "\(program.displayName) · \(program.summaryLine)"
        message.accessibilityLabel = "LiftLog program: \(program.displayName), \(program.summaryLine)"

        let layout = MSMessageTemplateLayout()
        layout.image = renderImage(for: program)
        layout.caption = program.displayName
        layout.subcaption = program.summaryLine
        message.layout = layout
        return message
    }
}

/// Dark high-contrast cycle card rendered into `MSMessageTemplateLayout.image`:
/// 2-column numbered slot grid (solid green workouts, dashed blue rest days) + muscle set totals.
/// Scales cleanly from 1 to 14 slots without truncating any slot row.
struct ProgramBubbleCard: View {
    let program: SharedProgram

    private static let cardBg = Color(red: 0.075, green: 0.082, blue: 0.092)
    private static let restAccent = Color(red: 0.62, green: 0.76, blue: 1.0)
    private static let mutedText = Color(white: 0.62)

    var body: some View {
        let summaries = program.slotSummaries
        let dense = summaries.count > 8
        let muscles = program.plannedSets.prefix(4)
        VStack(alignment: .leading, spacing: dense ? 8 : 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("LIFTLOG PROGRAM")
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(Color.liftGreen)
                Spacer()
                if program.totalPlannedSets > 0 {
                    Text("\(program.totalPlannedSets) sets / cycle")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Self.mutedText)
                }
            }

            let columns = summaries.count == 1
                ? [GridItem(.flexible())]
                : [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

            LazyVGrid(columns: columns, alignment: .leading, spacing: dense ? 5 : 6) {
                ForEach(summaries, id: \.index) { slot in
                    slotTile(slot, dense: dense)
                }
            }

            if !muscles.isEmpty {
                Rectangle()
                    .fill(Color.white.opacity(0.09))
                    .frame(height: 1)
                Text(muscles.map { "\($0.muscle) \($0.sets)" }.joined(separator: " · "))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Self.mutedText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, dense ? 12 : 14)
        .frame(width: 340, alignment: .leading)
        .background(Self.cardBg)
        .environment(\.colorScheme, .dark)
    }

    private func slotTile(_ slot: SharedProgram.SlotSummary, dense: Bool) -> some View {
        HStack(spacing: 6) {
            Text("\(slot.index + 1)")
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(slot.isRest ? Self.restAccent : Color.liftGreen)
            Text(slot.title)
                .font(.system(size: 12, weight: slot.isRest ? .medium : .semibold))
                .foregroundStyle(slot.isRest ? Self.restAccent : Color.white)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, dense ? 5 : 6.5)
        .background(
            slot.isRest ? Self.restAccent.opacity(0.09) : Color.liftGreen.opacity(0.12),
            in: .rect(cornerRadius: 8)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    slot.isRest ? Self.restAccent.opacity(0.45) : Color.liftGreen.opacity(0.30),
                    style: StrokeStyle(lineWidth: 1, dash: slot.isRest ? [4, 3] : [])
                )
        }
    }
}
