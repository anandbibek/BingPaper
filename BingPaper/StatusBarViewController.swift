//
//  StatusBarViewController.swift
//  BingPaper
//
//  Created by Peng Jingwen on 2015-03-13.
//  Copyright (c) 2015 Peng Jingwen. All rights reserved.
//

import Cocoa
import MASPreferences

class StatusBarViewController: NSViewController {
    var timerTask = Timer()
    private var refreshInProgress = false
    private var needsStartupRefresh = true
    private var workspaceObservers: [NSObjectProtocol] = []
    private var preferencesObserver: NSObjectProtocol?
    private var displayedRegion: String?
    private var pendingRegionRefresh = false
    var bingPictureManager = BingPictureManager()
    
    var previousDateString = ""
    var nextDateString = ""
    var wallpaperInfoUrlString = ""
    
    var preferencesWindowController: NSWindowController?
    
    @IBOutlet weak var previousDayButton: NSButton!
    @IBOutlet weak var todayButton: NSButton!
    @IBOutlet weak var nextDayButton: NSButton!
    @IBOutlet weak var dateTextField: NSTextField!
    @IBOutlet weak var wallpaperInfoButton: NSButton!
    
    
    override func awakeFromNib() {
        synchronizeRegionSelection(refresh: false)
        wallpaperInfoButton.cell?.wraps = true
        wallpaperInfoButton.cell?.lineBreakMode = .byWordWrapping
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        setupDockIcon()
        setupTimerTask()
        preferencesObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.synchronizeRegionSelection() }
        
        if let currentDate = SharedPreferences.string(forKey: SharedPreferences.Key.CurrentSelectedImageDate) {
            _ = jumpToDate(currentDate)
        }
        
        downloadWallpapers()
    }
    
    func synchronizeRegionSelection(refresh: Bool = true) {
        let region = SharedPreferences.string(forKey: SharedPreferences.Key.CurrentSelectedBingRegion) ?? ""
        guard displayedRegion != region else { return }
        displayedRegion = region
        guard refresh else { return }
        needsStartupRefresh = true
        previousDayButton.isEnabled = false
        nextDayButton.isEnabled = false
        dateTextField.stringValue = ""
        wallpaperInfoUrlString = ""
        wallpaperInfoButton.title = NSLocalizedString("Fetching...", comment: "N/A")
        wallpaperInfoButton.isEnabled = false
        if refreshInProgress {
            pendingRegionRefresh = true
        } else {
            refreshWallpaper(automatically: false)
        }
    }

    func setupDockIcon() {
        if SharedPreferences.bool(forKey: SharedPreferences.Key.WillDisplayIconInDock) {
            NSApplication.shared.setActivationPolicy(NSApplication.ActivationPolicy.regular)
        } else {
            NSApplication.shared.setActivationPolicy(NSApplication.ActivationPolicy.accessory)
        }
    }
    
    deinit {
        timerTask.invalidate()
        if let observer = preferencesObserver { NotificationCenter.default.removeObserver(observer) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func setupTimerTask() {
        timerTask.invalidate()
        timerTask = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.downloadWallpapers()
        }
        RunLoop.main.add(timerTask, forMode: .common)
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in self?.downloadWallpapers() })
        }
    }

    @objc func downloadWallpapers() {
        guard !refreshInProgress,
              SharedPreferences.bool(forKey: SharedPreferences.Key.WillAutoDownloadNewImages) else { return }
        let boundary = DailyRefreshSchedule.boundary(at: Date())
        let lastRefresh = UserDefaults.standard.object(forKey: SharedPreferences.Key.LastAutomaticRefresh) as? Date
        guard DailyRefreshSchedule.isDue(lastRefresh: lastRefresh, boundary: boundary, startup: needsStartupRefresh) else { return }
        refreshWallpaper(automatically: true, boundary: boundary)
    }

    private func refreshWallpaper(automatically: Bool, boundary: Date = Date()) {
        guard !refreshInProgress,
              let workDir = SharedPreferences.string(forKey: SharedPreferences.Key.DownloadedImagesStoragePath),
              let region = SharedPreferences.string(forKey: SharedPreferences.Key.CurrentSelectedBingRegion) else { return }
        refreshInProgress = true
        todayButton.isEnabled = false
        todayButton.title = NSLocalizedString("Fetching...", comment: "N/A")
        bingPictureManager.fetchLastWallpaper(workDir: workDir, atRegin: region) { [weak self] date in
            guard let self = self else { return }
            defer {
                self.refreshInProgress = false
                self.todayButton.isEnabled = true
                self.todayButton.title = NSLocalizedString("Today !", comment: "N/A")
                if self.pendingRegionRefresh {
                    self.pendingRegionRefresh = false
                    self.refreshWallpaper(automatically: false)
                }
            }
            // Ignore a result if preferences changed during the download.
            guard region == SharedPreferences.string(forKey: SharedPreferences.Key.CurrentSelectedBingRegion),
                  workDir == SharedPreferences.string(forKey: SharedPreferences.Key.DownloadedImagesStoragePath) else { return }
            guard let date = date else {
                if self.wallpaperInfoUrlString.isEmpty {
                    self.wallpaperInfoButton.title = NSLocalizedString("Could not load wallpaper. Select Today to retry.", comment: "N/A")
                }
                return
            }
            if automatically && !SharedPreferences.bool(forKey: SharedPreferences.Key.WillAutoDownloadNewImages) { return }
            let apply = !automatically || SharedPreferences.bool(forKey: SharedPreferences.Key.WillAutoChangeWallpaper)
            if apply && !self.jumpToDate(date) { return }
            if automatically {
                UserDefaults.standard.set(boundary, forKey: SharedPreferences.Key.LastAutomaticRefresh)
                self.needsStartupRefresh = false
            }
            self.bingPictureManager.fetchWallpapers(workDir: workDir, atRegin: region)
        }
    }

    func jumpToDate(_ date: String) -> Bool {
        if let workDir = SharedPreferences.string(forKey: SharedPreferences.Key.DownloadedImagesStoragePath),
            let region = SharedPreferences.string(forKey: SharedPreferences.Key.CurrentSelectedBingRegion) {
            
            if bingPictureManager.checkWallpaperExist(workDir: workDir, onDate: date, atRegion: region) {
                guard bingPictureManager.setWallpaper(workDir: workDir, onDate: date, atRegion: region) else { return false }
                let info = bingPictureManager.getWallpaperInfo(workDir: workDir, onDate: date, atRegion: region)
                var infoString = info.copyright
                //infoString = infoString.replacingOccurrences(of: ",", with: "\n")
                infoString = infoString.replacingOccurrences(of: "(", with: "\n")
                infoString = infoString.replacingOccurrences(of: ")", with: "")
                
                wallpaperInfoButton.title = infoString
                wallpaperInfoUrlString = info.copyrightLink
                wallpaperInfoButton.isEnabled = URL(string: info.copyrightLink)?.scheme == "https"
                
                dateTextField.stringValue = date
                SharedPreferences.set(date, forKey: SharedPreferences.Key.CurrentSelectedImageDate)
                
                let searchLimit = 365
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd"
                
                if let date = formatter.date(from: date) {
                    previousDayButton.isEnabled = false
                    for index in 1...searchLimit {
                        let timeInterval = TimeInterval(-3600 * 24 * index)
                        let anotherDay = date.addingTimeInterval(timeInterval)
                        let anotherDayString = formatter.string(from: anotherDay)
                        
                        if bingPictureManager.checkWallpaperExist(workDir: workDir, onDate: anotherDayString, atRegion: region) {
                            previousDateString = anotherDayString
                            previousDayButton.isEnabled = true
                            
                            break
                        }
                    }
                }
                
                if let date = formatter.date(from: date) {
                    nextDayButton.isEnabled = false
                    for index in 1...searchLimit {
                        let timeInterval = TimeInterval(3600 * 24 * index)
                        let anotherDay = date.addingTimeInterval(timeInterval)
                        let anotherDayString = formatter.string(from: anotherDay)
                        
                        if bingPictureManager.checkWallpaperExist(workDir: workDir, onDate: anotherDayString, atRegion: region) {
                            nextDateString = anotherDayString
                            nextDayButton.isEnabled = true
                            
                            break
                        }
                    }
                }

                return true
            }
        }
        
        return false
    }
    
    func jumpToToday() {
        refreshWallpaper(automatically: false)
    }

    @IBAction func logoClicked(_ sender: NSButton) {
        if let path = SharedPreferences.string(forKey: SharedPreferences.Key.DownloadedImagesStoragePath) {
            NSWorkspace.shared.open(URL(filePath: path))
        }
    }
    
    @IBAction func previousDay(_ sender: NSButton) {
        _ = jumpToDate(previousDateString)
    }
    
    @IBAction func today(_ sender: NSButton) {
        jumpToToday()
    }
    
    @IBAction func nextDay(_ sender: NSButton) {
        _ = jumpToDate(nextDateString)
    }

    @IBAction func wallpaperInfoButtonClicked(_ sender: NSButton) {
        guard let url = URL(string: wallpaperInfoUrlString), ["http", "https"].contains(url.scheme) else { return }
        NSWorkspace.shared.open(url)
    }
    
    @IBAction func launchPreferencesWindow(_ sender: NSButton) {
        if (preferencesWindowController == nil) {
            preferencesWindowController = MASPreferencesWindowController.init(
                viewControllers: [GeneralPreferencesViewController(), AboutPreferencesViewController()],
                title: NSLocalizedString("BingPaper Preferences", comment: "N/A")
            )
        }
        
        preferencesWindowController?.showWindow(self)
        preferencesWindowController?.window?.makeKeyAndOrderFront(self)
        
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    
    @IBAction func quitApplication(_ sender: NSButton) {
        NSApplication.shared.terminate(nil)
    }
    
}
