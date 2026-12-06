# LiftLog for Mac

A routine builder for [LiftLog](https://github.com/SaiNissankula/LiftLog), the strength logger for iPhone. Plan on the big screen and lift with the phone.

![Routine builder](docs/routine-builder.png)

- **Drag and drop.** The routine you're building is on the left and the exercise library is on the right. Drag exercises in, drag them to reorder, or double-click to add one to the end.
- **Edit inline.** Sets, rep range, rest and target RPE are set on each card. Supersets are linked with the chain button, and there's a time estimate for the whole routine.
- **Library.** Search, filter by muscle or equipment, and add your own exercises. These include dumbbell and kettlebell singles or pairs, left/right exercises and carries.
- **History, read-only.** Workouts logged on the iPhone show up here. The Mac never logs a workout.

## Same data as the iPhone

Both apps use one data model: the **LiftLogKit** Swift package in the [LiftLog repo](https://github.com/SaiNissankula/LiftLog). They also use one iCloud container, `iCloud.com.sainissankula.liftlog`. A model change in LiftLog reaches this app at its next build, so the two can't drift apart.

- **Both Debug and Release builds** sync through iCloud (the `CLOUDKIT` flag). Debug uses `Config/LiftLogMac-Dev.entitlements` and CloudKit's development environment. Release uses `Config/LiftLogMac-AppStore.entitlements` and production. Both need the paid developer team. CI builds without signing.
- Debug also allows the sandbox to reach `com.apple.cloudd`. Without that exception, CloudKit setup failed with "Error connecting to CloudKit daemon" when the app was launched outside Xcode on this macOS beta.

The weight unit is set in Settings (⌘,). Weights are stored as plain numbers in the unit you use on the phone, so set the same one on both.

## Running it

Open `LiftLogMac.xcodeproj` in Xcode 27 and run the **LiftLogMac** scheme. Xcode fetches LiftLogKit on its own.

In a Debug build, `-sample` fills an empty store with a routine and one past workout (only with iCloud off, so samples never sync to the phone). `-syncReport` prints iCloud sync events and store counts for a minute, and `-syncProbe add|remove` writes or deletes a "Mac sync test" routine to check Mac → phone. `-snapshot name.png` saves the window as a PNG in the app's sandboxed temp folder, then quits.

GitHub Actions builds every pull request and every push to main. The data model and routine-editing tests live with LiftLogKit in the LiftLog repo.
