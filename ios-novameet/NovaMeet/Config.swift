// Config.swift - ecrit par ci/setup-config.py a la compilation.
//
// Seules des valeurs PUBLIQUES sont presentes ici : l'URL du projet et la cle publishable/anon.
// Elles sont destinees a etre embarquees dans l'application. Aucune cle secrete (service_role,
// sb_secret_) ne doit jamais figurer dans ce fichier : Supa.swift refuse de demarrer si c'en est une.
//
// Projet : NovaMeet / konpsvqdyqrbmcfefabu (organisation NovaMeet V2).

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
