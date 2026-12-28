// Config.swift - configuration publique du Build 53.
import Foundation

enum Config {
    nonisolated static let EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY = ""
    nonisolated static let EXPO_PUBLIC_SUPABASE_ANON_KEY = "sb_publishable_vWQwn8GVzORZYn2N8bZMVg_wRjupoUd"
    nonisolated static let EXPO_PUBLIC_SUPABASE_URL = "https://konpsvqdyqrbmcfefabu.supabase.co"
    nonisolated static let EXPO_PUBLIC_TOOLKIT_URL = "https://toolkit.rork.com"

    nonisolated static let allValues: [String: String] = [
        "EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY": EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY,
        "EXPO_PUBLIC_SUPABASE_ANON_KEY": EXPO_PUBLIC_SUPABASE_ANON_KEY,
        "EXPO_PUBLIC_SUPABASE_URL": EXPO_PUBLIC_SUPABASE_URL,
        "EXPO_PUBLIC_TOOLKIT_URL": EXPO_PUBLIC_TOOLKIT_URL,
    ]
}
