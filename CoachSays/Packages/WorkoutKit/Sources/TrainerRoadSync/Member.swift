import Foundation
import WorkoutCore
import Persistence

public struct Member: Codable, Equatable {
    public var memberID: Int
    public var username: String
    public var email: String?
    public var firstName: String?
    public var lastName: String?
    public var userActive: Bool?
    public var validUntil: String?
    public var loginText: String?
    public var ftp: Int?
    public var lthr: Int?
    public var hideWorkoutText: Bool?
    public var ftpUpdated: String?
    public var lthrUpdated: String?
    public var postWorkoutsToFacebook: Bool?
    public var dob: String?
    public var circumference: Int?
    public var units: Int?
    public var isMale: Bool?
    public var lastUpdate: String?
    public var lastLoginApp: String?
    public var lastLoginWebsite: String?
    public var weightUpdated: String?

    public enum CodingKeys: String, CodingKey {
        case memberID = "MemberId"
        case username = "Username"
        case email = "Email"
        case firstName = "FirstName"
        case lastName = "LastName"
        case userActive = "UserActive"
        case validUntil = "ValidUntil"
        case loginText = "LoginText"
        case ftp = "FTP"
        case lthr = "LTHR"
        case hideWorkoutText = "HideWorkoutText"
        case ftpUpdated = "FTPUpdated"
        case lthrUpdated = "LTHRUpdated"
        case postWorkoutsToFacebook = "PostWorkoutsToFacebook"
        case dob = "DOB"
        case circumference = "Circumference"
        case units = "Units"
        case isMale = "IsMale"
        case lastUpdate = "LastUpdate"
        case lastLoginApp = "LastLoginApp"
        case lastLoginWebsite = "LastLoginWebsite"
        case weightUpdated = "WeightUpdated"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // API returns MemberId as a JSON string, not an integer
        if let idInt = try? c.decode(Int.self, forKey: .memberID) {
            memberID = idInt
        } else {
            let idStr = try c.decode(String.self, forKey: .memberID)
            guard let parsed = Int(idStr) else {
                throw DecodingError.dataCorruptedError(forKey: .memberID, in: c,
                    debugDescription: "MemberId '\(idStr)' is not a valid integer")
            }
            memberID = parsed
        }
        username = (try? c.decode(String.self, forKey: .username)) ?? ""
        email = try? c.decode(String.self, forKey: .email)
        firstName = try? c.decode(String.self, forKey: .firstName)
        lastName = try? c.decode(String.self, forKey: .lastName)
        userActive = try? c.decode(Bool.self, forKey: .userActive)
        validUntil = try? c.decode(String.self, forKey: .validUntil)
        loginText = try? c.decode(String.self, forKey: .loginText)
        ftp = try? c.decode(Int.self, forKey: .ftp)
        lthr = try? c.decode(Int.self, forKey: .lthr)
        hideWorkoutText = try? c.decode(Bool.self, forKey: .hideWorkoutText)
        ftpUpdated = try? c.decode(String.self, forKey: .ftpUpdated)
        lthrUpdated = try? c.decode(String.self, forKey: .lthrUpdated)
        postWorkoutsToFacebook = try? c.decode(Bool.self, forKey: .postWorkoutsToFacebook)
        dob = try? c.decode(String.self, forKey: .dob)
        circumference = try? c.decode(Int.self, forKey: .circumference)
        units = try? c.decode(Int.self, forKey: .units)
        isMale = try? c.decode(Bool.self, forKey: .isMale)
        lastUpdate = try? c.decode(String.self, forKey: .lastUpdate)
        lastLoginApp = try? c.decode(String.self, forKey: .lastLoginApp)
        lastLoginWebsite = try? c.decode(String.self, forKey: .lastLoginWebsite)
        weightUpdated = try? c.decode(String.self, forKey: .weightUpdated)
    }
}
