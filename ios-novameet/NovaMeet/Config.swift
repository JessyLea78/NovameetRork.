// Config.swift - configuration publique du Build 53 de secours.
import Foundation

enum Config {
    nonisolated static let EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY = ""
    nonisolated static let EXPO_PUBLIC_SUPABASE_ANON_KEY = "sb_publishable_70YLpQ__6ZuYV9ARg4wGXw_Jreziraq"
    nonisolated static let EXPO_PUBLIC_SUPABASE_URL = "https://uarvcwrvizinkmgosgqr.supabase.co"
    nonisolated static let EXPO_PUBLIC_TOOLKIT_URL = "https://toolkit.rork.com"

    nonisolated static let allValues: [String: String] = [
        "EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY": EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY,
        "EXPO_PUBLIC_SUPABASE_ANON_KEY": EXPO_PUBLIC_SUPABASE_ANON_KEY,
        "EXPO_PUBLIC_SUPABASE_URL": EXPO_PUBLIC_SUPABASE_URL,
        "EXPO_PUBLIC_TOOLKIT_URL": EXPO_PUBLIC_TOOLKIT_URL,
    ]
}
