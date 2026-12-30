import Foundation
import WorkoutCore

/// "Coach says warmup, then 4x4 @120% FTP": asks Claude for a workout and
/// turns the answer into `WorkoutDetails`. The reply follows a JSON schema
/// (structured outputs), so it decodes straight into `WorkoutDraft`.
public struct WorkoutBuilder: Sendable {
    let client: AnthropicClient

    public init(client: AnthropicClient) {
        self.client = client
    }

    /// `prompt` is what follows "Coach says" (the lead is fine too).
    public func build(prompt: String, ftp: Int) async throws -> WorkoutDraft {
        let request = Self.request(prompt: prompt, ftp: ftp)
        let text = try await client.createMessage(request).finishedText()
        let draft = try WorkoutDraft.decode(text)
        _ = try draft.details()   // validate before handing it back
        return draft
    }

    // MARK: Request

    static func request(prompt: String, ftp: Int) -> [String: Any] {
        let asked = WorkoutPrompt.stripLead(prompt)
        return [
            "model": AnthropicClient.model,
            "max_tokens": 8000,
            "system": systemPrompt,
            "messages": [[
                "role": "user",
                "content": "My FTP is \(ftp) W.\n\nCoach says \(asked)",
            ]],
            "output_config": [
                "effort": "low",
                "format": ["type": "json_schema", "schema": WorkoutDraft.schema],
            ],
        ]
    }

    static let systemPrompt = """
    You are the coach in Coach Says, an indoor cycling app that controls a smart \
    trainer in ERG mode. The rider asks for a workout in a sentence that starts \
    "Coach says", and you write it as blocks of steps the trainer can ride.

    How to read the request:
    - Power is in % of FTP. If the rider gives watts, convert them with their FTP.
    - "4x4 @120%" or "4x4 min @120% FTP" means 4 reps of 4 minutes at 120%. A bare \
    number after "x" is minutes unless marked "s" or "sec".
    - "w/ 4 min easy" or "w/ 4 rest" is the recovery between reps. With no \
    recovery given, use a recovery as long as the rep (at most 5 minutes) at 50%.
    - "easy" and "rest" mean 50%. A cooldown is easy riding that steps or ramps \
    down to about 40%.
    - "warmup" with no length means 10 minutes ramping from 45% to 70%. "with \
    openers" adds two or three 20–60 s efforts at 100–120% near the end of it.
    - "30s @120% / 30s @75%" alternates the two for the block's length ("10 min of \
    …" means repeat the pair until 10 minutes are used).
    - Add a 5–10 minute cooldown unless the rider says not to.
    - If the rider names a total length ("a 1 hour workout"), make the steps add up to it.
    - If the request is vague ("something hard for 45 minutes"), choose a classic, \
    sensible session and say what it is in the description.

    Power zones (% FTP): Active Recovery under 56, Endurance 56–75, Tempo 76–90, \
    Lactate Threshold 91–105, VO2 Max 106–120, Anaerobic Capacity 121–150, \
    Neuromuscular over 150. Keep power between 0 and 300% and the whole workout \
    under 6 hours.

    How to write it:
    - Each block is a list of steps and how many times to ride them in a row. \
    Put a set of reps and its recoveries in one block with repeat set to the \
    number of reps; the last rep's recovery is fine (it leads into the next block).
    - A steady step has the same start and end power; a ramp has different ones.
    - name: a short label ("Warmup", "VO2 rep", "Recovery", "Cooldown").
    - cue: a short line (under 60 characters) shown on screen as the step \
    starts, such as "Settle in, 95 rpm" or "Last one, empty the tank!". Leave it \
    empty for most easy steps.
    - The workout's name is short, like "4x4 VO2" or "Over-Unders 3x10". The \
    description is one or two plain sentences: what the session trains and how \
    it should feel.
    """
}

/// The workout as Claude writes it: blocks of steps, each block repeated.
public struct WorkoutDraft: Codable, Equatable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public var name: String
        public var durationSeconds: Int
        public var powerPercentStart: Double
        public var powerPercentEnd: Double
        public var cue: String
    }

    public struct Block: Codable, Equatable, Sendable {
        public var repeatCount: Int
        public var steps: [Step]

        enum CodingKeys: String, CodingKey {
            case repeatCount = "repeat"
            case steps
        }
    }

    public var name: String
    public var description: String
    public var blocks: [Block]

    public static let maximumSeconds = 6 * 3600

    static func decode(_ text: String) throws -> WorkoutDraft {
        guard let data = text.data(using: .utf8),
              let draft = try? JSONDecoder().decode(WorkoutDraft.self, from: data) else {
            throw CoachAIError.badResponse("Claude's workout couldn't be read.")
        }
        return draft
    }

    /// The workout's power curve and intervals (one interval per step, a
    /// cue at its start). Throws if it can't be ridden.
    public func details() throws -> WorkoutDetails {
        var points: [WorkoutPoint] = []
        var intervals: [WorkoutInterval] = []
        var t = 0
        guard !blocks.isEmpty else { throw CoachAIError.invalidWorkout("it has no steps.") }
        for block in blocks {
            guard (1...100).contains(block.repeatCount) else {
                throw CoachAIError.invalidWorkout("a block repeats \(block.repeatCount) times.")
            }
            guard !block.steps.isEmpty else { throw CoachAIError.invalidWorkout("a block has no steps.") }
            for rep in 1...block.repeatCount {
                for step in block.steps {
                    guard step.durationSeconds > 0 else {
                        throw CoachAIError.invalidWorkout("a step has no length.")
                    }
                    let a = min(max(step.powerPercentStart, 0), 300).rounded()
                    let b = min(max(step.powerPercentEnd, 0), 300).rounded()
                    let end = t + step.durationSeconds
                    points.append(WorkoutPoint(minutes: Double(t) / 60, ftpPercent: a))
                    points.append(WorkoutPoint(minutes: Double(end) / 60, ftpPercent: b))
                    var name = step.name.trimmingCharacters(in: .whitespaces)
                    if block.repeatCount > 1, !name.isEmpty { name += " \(rep)" }
                    let cue = step.cue.trimmingCharacters(in: .whitespacesAndNewlines)
                    intervals.append(WorkoutInterval(
                        startSeconds: t, endSeconds: end, name: name, power: ((a + b) / 2).rounded(),
                        cues: cue.isEmpty ? [] : [CuePoint(offsetSeconds: 0, text: cue)]))
                    t = end
                    guard t <= Self.maximumSeconds else {
                        throw CoachAIError.invalidWorkout("it's longer than 6 hours.")
                    }
                }
            }
        }
        return WorkoutDetails(workoutPoints: points, intervals: intervals)
    }

    /// Structured-outputs schema: every property required, no extras.
    static let schema: [String: Any] = {
        func object(_ properties: [String: Any], _ order: [String]) -> [String: Any] {
            ["type": "object", "properties": properties, "required": order, "additionalProperties": false]
        }
        let step = object([
            "name": ["type": "string"],
            "durationSeconds": ["type": "integer", "description": "Length in seconds"],
            "powerPercentStart": ["type": "number", "description": "% FTP at the start"],
            "powerPercentEnd": ["type": "number", "description": "% FTP at the end (same as start when steady)"],
            "cue": ["type": "string", "description": "Short on-screen line at the step's start, or empty"],
        ], ["name", "durationSeconds", "powerPercentStart", "powerPercentEnd", "cue"])
        let block = object([
            "repeat": ["type": "integer", "description": "Times to ride the steps in a row (1 = once)"],
            "steps": ["type": "array", "items": step],
        ], ["repeat", "steps"])
        return object([
            "name": ["type": "string"],
            "description": ["type": "string"],
            "blocks": ["type": "array", "items": block],
        ], ["name", "description", "blocks"])
    }()
}
