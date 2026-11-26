//
//  Shared.swift
//  BingPaper
//
//  Created by Jingwen Peng on 2016-09-28.
//  Copyright © 2016 Jingwen Peng. All rights reserved.
//

import Cocoa
import ServiceManagement

class SharedBingRegion {
    static let All = [
        "Argentina": "AR",
        "Australia": "AU",
        "Austria": "AT",
        "Belgium": "BE",
        "Brazil": "BR",
        "Canada": "CA",
        "Chile": "CL",
        "Denmark": "DK",
        "Finland": "FI",
        "France": "FR",
        "Germany": "DE",
        "Hong Kong SAR": "HK",
        "India": "IN",
        "Indonesia": "ID",
        "Italy": "IT",
        "Japan": "JP",
        "Korea": "KR",
        "Malaysia": "MY",
        "Mexico": "MX",
        "Netherlands": "NL",
        "New Zealand": "NZ",
        "Norway": "NO",
        "China": "CN",
        "Poland": "PL",
        "Portugal": "PT",
        "Philippines": "PH",
        "Russia": "RU",
        "Saudi Arabia": "SA",
        "South Africa": "ZA",
        "Spain": "ES",
        "Sweden": "SE",
        "Switzerland": "CH",
        "Taiwan": "TW",
        "Turkey": "TR",
        "United Kingdom": "GB",
        "United States": "US",
    ]
}

class SharedPreferences {
    
    class Key {
        static let LastAutomaticRefresh = "LastAutomaticRefresh"
        static let WillLaunchOnSystemStartup = "WillLaunchOnSystemStartup"
        static let WillDisplayIconInDock = "WillDisplayIconInDock"
        static let WillAutoDownloadNewImages = "WillAutoDownloadNewImages"
        static let WillAutoChangeWallpaper = "WillAutoChangeWallpaper"
        static let DownloadedImagesStoragePath = "DownloadedImagesStoragePath"
        static let CurrentSelectedBingRegion = "CurrentSelectedBingRegion"
        static let CurrentSelectedImageDate = "CurrentSelectedImageDate"
    }
    
    static let Defaults = [
        Key.DownloadedImagesStoragePath: "\(NSHomeDirectory())/Pictures/BingPaper",
        Key.CurrentSelectedBingRegion: "",
    ]
    
    static func bool(forKey: String) -> Bool {
        if UserDefaults.standard.object(forKey: forKey) == nil {
            return [Key.WillLaunchOnSystemStartup, Key.WillAutoDownloadNewImages,
                    Key.WillAutoChangeWallpaper].contains(forKey)
        }
        return UserDefaults.standard.bool(forKey: forKey)
    }
    
    static func boolInt(forKey: String) -> Int {
        return bool(forKey: forKey) ? 1 : 0
    }
    
    static func set(_ value: Bool, forKey defaultName: String) {
        UserDefaults.standard.set(value, forKey: defaultName)
    }
    
    static func string(forKey: String) -> String? {
        if let value = UserDefaults.standard.string(forKey: forKey) {
            return value
        }
        return Defaults[forKey]
    }
    
    static func set(_ value: String, forKey defaultName: String) {
        UserDefaults.standard.set(value, forKey: defaultName)
    }
    
    static func clear() {
        for item in UserDefaults.standard.dictionaryRepresentation() {
            UserDefaults.standard.removeObject(forKey: item.key)
        }
    }
}



// The main app registers directly on macOS 14 and later.
enum LaunchAtLogin {
    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status == .notRegistered { try service.register() }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
        // Retire the legacy helper after the replacement registration succeeds.
        SMLoginItemSetEnabled("io.pjw.mac.BingPaperLoginItem" as CFString, false)
    }
}

enum DailyRefreshSchedule {
    // Calendar arithmetic preserves 6 AM across daylight saving changes.
    static func boundary(at date: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: date)!
        return date >= today ? today : calendar.date(byAdding: .day, value: -1, to: today)!
    }

    static func isDue(lastRefresh: Date?, boundary: Date, startup: Bool) -> Bool {
        return startup || lastRefresh.map { $0 < boundary } ?? true
    }
}
