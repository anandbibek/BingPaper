//
//  BingPictureManager.swift
//  BingPaper
//
//  Created by Jingwen Peng on 2015-07-12.
//  Copyright (c) 2015 Jingwen Peng. All rights reserved.
//

import Cocoa

enum DataError: Error {
    case invalidURL
    case invalidData
    case invalidResponse
    case message(_ error: Error?)
}

class BingPictureManager {
    let netRequest = NSMutableURLRequest()
    let fileManager = FileManager.default
    
    var pastWallpapersRange = 8
    
    init() {
        netRequest.cachePolicy = NSURLRequest.CachePolicy.useProtocolCachePolicy
        netRequest.timeoutInterval = 15
        netRequest.httpMethod = "GET"
    }
    
    fileprivate func buildInfoPath(workDir: String, onDate: String, atRegion: String) -> String {
        if atRegion == "" {
            return "\(workDir)/\(onDate).json"
        }
        return "\(workDir)/\(onDate)_\(atRegion).json"
    }
    
    fileprivate func buildImagePath(workDir: String, onDate: String, atRegion: String) -> String {
        if atRegion == "" {
            return "\(workDir)/\(onDate).jpg"
        }
        return "\(workDir)/\(onDate)_\(atRegion).jpg"
    }
    
    fileprivate func checkAndCreateWorkDirectory(workDir: String) {
        try? fileManager.createDirectory(atPath: workDir, withIntermediateDirectories: true, attributes: nil)
    }
    
    // Complete only after both metadata and image are safely stored.
    fileprivate func obtainWallpaper(workDir: String, atIndex: Int, atRegion: String,
                                     completion: @escaping (String?) -> Void) {
        let url = "https://www.bing.com/HpImageArchive.aspx?format=js&n=1&idx=\(atIndex)&cc=\(atRegion)"
        fetchData(url: url) { result in
            guard case .success(let data) = result,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let images = json["images"] as? [[String: Any]],
                  let image = images.first,
                  let startDate = image["startdate"] as? String,
                  let urlBase = image["urlbase"] as? String else {
                completion(nil)
                return
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd"
            guard let date = formatter.date(from: startDate) else {
                completion(nil)
                return
            }
            formatter.dateFormat = "yyyy-MM-dd"
            let dateString = formatter.string(from: date)
            let infoPath = self.buildInfoPath(workDir: workDir, onDate: dateString, atRegion: atRegion)
            let imagePath = self.buildImagePath(workDir: workDir, onDate: dateString, atRegion: atRegion)
            self.checkAndCreateWorkDirectory(workDir: workDir)
            do {
                try data.write(to: URL(fileURLWithPath: infoPath), options: .atomic)
            } catch {
                completion(nil)
                return
            }
            if NSImage(contentsOfFile: imagePath) != nil {
                completion(dateString)
                return
            }
            self.fetchData(url: "https://www.bing.com\(urlBase)_UHD.jpg") { result in
                guard case .success(let imageData) = result,
                      NSImage(data: imageData) != nil else {
                    completion(nil)
                    return
                }
                do {
                    try imageData.write(to: URL(fileURLWithPath: imagePath), options: .atomic)
                    completion(dateString)
                } catch {
                    completion(nil)
                }
            }
        }
    }

    func fetchData(url: String, completion: @escaping (Result<Data, Error>) -> Void) {
        guard let url = URL(string: url) else {
            completion(.failure(DataError.invalidURL))
            return
        }
        
        URLSession.shared.dataTask(with: url) { data, response, error in
            guard let data else {
                completion(.failure(DataError.invalidData))
                return
            }
            guard let response = response as? HTTPURLResponse, 200 ... 299  ~= response.statusCode else {
                completion(.failure(DataError.invalidResponse))
                return
            }
            print("Download complete \(url.absoluteString)")
            completion(.success(data))
        }.resume()
    }
    
    func fetchWallpapers(workDir: String, atRegin: String) {
        for index in -1...pastWallpapersRange {
            obtainWallpaper(workDir: workDir, atIndex: index, atRegion: atRegin) { _ in }
        }
    }
    
    func fetchLastWallpaper(workDir: String, atRegin: String, completion: @escaping (String?) -> Void) {
        obtainWallpaper(workDir: workDir, atIndex: 0, atRegion: atRegin) { date in
            DispatchQueue.main.async { completion(date) }
        }
    }
    
    func checkWallpaperExist(workDir: String, onDate: String, atRegion: String) -> Bool {
        if fileManager.fileExists(atPath: buildImagePath(workDir: workDir, onDate: onDate, atRegion: atRegion)) {
            return true
        }
        return false
    }
    
    func getWallpaperInfo(workDir: String, onDate: String, atRegion: String) -> (copyright: String, copyrightLink: String) {
        let jsonString = try? String.init(contentsOfFile: buildInfoPath(workDir: workDir, onDate: onDate, atRegion: atRegion))
        
        if let jsonData = jsonString?.data(using: String.Encoding.utf8) {
            let data = try? JSONSerialization.jsonObject(with: jsonData, options: []) as AnyObject
            
            if let objects = data?.value(forKey: "images") as? [NSObject], let image = objects.first {
                if let copyrightString = image.value(forKey: "copyright") as? String,
                    let copyrightLinkString = image.value(forKey: "copyrightlink") as? String {
                    return (copyrightString, copyrightLinkString)
                }
            }
        }
        
        return ("", "")
    }
    
    @discardableResult
    func setWallpaper(workDir: String, onDate: String, atRegion: String) -> Bool {
        var succeeded = !NSScreen.screens.isEmpty
        if checkWallpaperExist(workDir: workDir, onDate: onDate, atRegion: atRegion) {
            NSScreen.screens.forEach({ (screen) in
                do {
                    try NSWorkspace.shared.setDesktopImageURL(
                    URL(fileURLWithPath: buildImagePath(workDir: workDir, onDate: onDate, atRegion: atRegion)),
                    for: screen,
                    options: [:]
                    )
                } catch {
                    succeeded = false
                }
            })
        } else {
            succeeded = false
        }
        return succeeded
    }
}
