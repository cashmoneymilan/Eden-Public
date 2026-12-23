import Foundation

/// DEBUG simulator only: `--life-server http://127.0.0.1:PORT --life-dev-login account:password` signs in to the
/// local fake backend (life-rebuild nutrition-tool/tests/food_sim_server.py), so end-to-end runs need no Apple ID
/// and never touch real records. LiveStore only honours loopback servers. Ignored everywhere else.
enum LiveDebug {
    static func devLogin(_ store: AppStore) async {
        #if DEBUG && targetEnvironment(simulator)
        guard let live = store.live, LaunchArgs.value("--life-server") != nil,
              let login = LaunchArgs.value("--life-dev-login"), let colon = login.firstIndex(of: ":") else { return }
        let name = String(login[..<colon]), password = String(login[login.index(after: colon)...])
        for _ in 0..<60 {
            if live.signedIn && !live.needsSignIn { return }
            if live.busy { try? await Task.sleep(for: .milliseconds(250)); continue }
            await live.signIn(name: name, password: password)
            if live.signedIn && !live.needsSignIn { return }
            try? await Task.sleep(for: .milliseconds(500))
        }
        print("LiveDebug: dev login did not complete: \(live.issue ?? "unknown")")
        #endif
    }

    /// DEBUG simulator only: `--live-offline-map` draws the live app from the cache files already in the app's
    /// container (copied from a phone for review), with no sign-in and no network.
    static var offlineReview: Bool {
        #if DEBUG && targetEnvironment(simulator)
        return LaunchArgs.has("--live-offline-map")
        #else
        return false
        #endif
    }

    static func offlineMap(_ store: AppStore) async {
        guard offlineReview, let live = store.live else { return }
        await store.healthSteps.refresh(now: store.clock.now)
        await LiveMapper.apply(live, to: store)
        print(LiveMapper.dump(store))
    }
}
