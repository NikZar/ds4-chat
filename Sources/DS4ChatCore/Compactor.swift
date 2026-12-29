import Foundation

/// The context policy of ds4-agent, with the same thresholds.
public enum Compactor {
    static let thinkingTokens = 4096

    public static func summaryBudget(_ ctx: Int) -> Int { min(max(ctx / 8, 256), 4096) }
    public static func tailBudget(_ ctx: Int) -> Int { max(min(ctx / 10, 50_000), 1) }

    /// Room kept free so that a summary can always be requested.
    public static func reserve(_ ctx: Int) -> Int {
        Tokens.estimate(prompt) + 128 + summaryBudget(ctx) + min(thinkingTokens, ctx / 8)
    }

    public static func shouldCompact(used: Int, ctx: Int) -> Bool {
        guard ctx > 0, used > 0 else { return false }
        if used >= ctx * 85 / 100 { return true }
        return ctx - used <= max(min(8192, ctx / 8), reserve(ctx))
    }

    /// Keep whole exchanges, as close as possible to the tail budget and never
    /// more than twice as long. Returns messages.count when none fits.
    public static func tailStart(_ messages: [Message], from first: Int, ctx: Int) -> Int {
        let budget = tailBudget(ctx)
        var best = messages.count, distance = budget, total = 0
        for i in stride(from: messages.count - 1, through: first, by: -1) {
            total += messages[i].estimatedTokens
            if total > 2 * budget { break }
            if messages[i].role == .user, abs(total - budget) <= distance {
                best = i
                distance = abs(total - budget)
            }
        }
        return best
    }

    public static func wrap(_ summary: String) -> String {
        """
        [Earlier conversation was compacted. Durable summary follows.]
        \(summary)
        [End compacted summary. Recent conversation continues verbatim below.]
        """
    }

    static let prompt = """
        Internal context compaction request. This is not a user request.
        Write a short handoff for continuing this conversation, in the user's language. \
        Start with three short lines in this order:
        - Current objective and any binding user constraints.
        - Latest state: what the last exchange established, and what remains uncertain.
        - Next step: the pending question or action, or 'complete' if there is none.

        Then preserve only the earlier facts needed to continue: user requirements and \
        preferences, names, numbers, decisions, corrections, and the essential content of \
        attached files and images. If commands were run, keep the files they changed, their \
        outcome, and what the user refused. Prefer the latest corrections. Omit the chronological log. \
        Do not invent facts or plans, and do not answer pending questions.
        Do not call any tool. Output only the compact summary.
        """
}
