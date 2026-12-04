import Foundation
@main enum Tests {
 static func main() throws {
  let directory=FileManager.default.temporaryDirectory.appendingPathComponent("clinical-outbox-"+UUID().uuidString)
  defer { try? FileManager.default.removeItem(at:directory) }
  let account=UUID(); let other=UUID()
  func sample(_ value:String,record:String?=nil)->ClinicalDisplayValue {
   ClinicalDisplayValue(event_id:UUID(),key:"future-metric",display_kind:record == nil ? "current":"history",title:"Future metric",section:"Synthetic",value:value,unit:"unit",source:"Synthetic",measured_at:record == nil ? nil:"2000-01-01T00:00:00Z",observed_at:"2026-11-21T00:00:00Z",record_id:record)
  }
  let outbox=try ClinicalSyncOutbox(accountID:account,directory:directory)
  let first=sample("A");try outbox.enqueue([first]);try outbox.enqueue([sample("A")])
  precondition(outbox.pendingCount==1,"unchanged readings must not duplicate")
  let second=sample("B");let again=sample("A")
  try outbox.enqueue([second,again]);precondition(outbox.pendingCount==3,"A-B-A changes must all survive")
  let recovered=try ClinicalSyncOutbox(accountID:account,directory:directory)
  precondition(recovered.page().map(\.event_id)==[first,second,again].map(\.event_id),"failed uploads must retry exact event IDs")
  try recovered.acknowledge([first]);precondition(recovered.pendingCount==2,"only acknowledged events are removed")
  let isolated=try ClinicalSyncOutbox(accountID:other,directory:directory);precondition(isolated.pendingCount==0,"account isolation")
  let a=sample("same",record:"source-a");let b=sample("same",record:"source-b")
  try recovered.enqueue([a,b]);let total=recovered.pendingCount;try recovered.enqueue([a,b]);precondition(recovered.pendingCount==total,"same-time source histories stay distinct without endless duplicates")
  try Data("corrupt".utf8).write(to:directory.appendingPathComponent(other.uuidString+".json"))
  do { _=try ClinicalSyncOutbox(accountID:other,directory:directory);fatalError("corruption silently discarded") } catch {}
  testBackgroundQueue(account: account, other: other)
  try testStepCheckpoint(account: account, other: other, directory: directory)
  print("Outbox tests passed: exact retries, restarts, acknowledgements, deduplication, recurrent values, source histories and account isolation.")
 }

 static func testBackgroundQueue(account: UUID, other: UUID) {
     let suite = "ClinicalSyncQueueTests.\(UUID().uuidString)"
     let preferences = UserDefaults(suiteName: suite)!
     defer { preferences.removePersistentDomain(forName: suite) }
     let queue = ClinicalSyncQueue(accountID: account, preferences: preferences)
     queue.enqueue(["steps", "sleep"])
     let first = queue.pending

     let reloaded = ClinicalSyncQueue(accountID: account, preferences: UserDefaults(suiteName: suite)!)
     precondition(reloaded.pending == first, "A relaunch must retain unprocessed measurements")
     precondition(ClinicalSyncQueue(accountID: other, preferences: preferences).pending.isEmpty, "Background work must be account-specific")

     reloaded.enqueue(["steps"])
     reloaded.acknowledge("steps", generation: first["steps"]!)
     reloaded.acknowledge(ClinicalSyncQueue.completion, generation: first[ClinicalSyncQueue.completion]!)
     precondition(reloaded.pending["steps"] != nil, "An older upload cannot clear a concurrent step notification")
     precondition(reloaded.pending[ClinicalSyncQueue.completion] != nil, "An older status upload cannot clear newer work")
     reloaded.acknowledge("sleep", generation: first["sleep"]!)
     precondition(reloaded.pending["sleep"] == nil, "Only the acknowledged generation is cleared")

     for (identifier, generation) in reloaded.pending { reloaded.acknowledge(identifier, generation: generation) }
     precondition(reloaded.pending.isEmpty)
     print("Background queue tests passed: account isolation, relaunch, and notifications during upload.")
 }

 static func testStepCheckpoint(account: UUID, other: UUID, directory: URL) throws {
     let checkpoint = try ClinicalStepCheckpoint(accountID: account, directory: directory)
     try checkpoint.acknowledge([("2026-01-02", 1_200)])

     let reloaded = try ClinicalStepCheckpoint(accountID: account, directory: directory)
     precondition(reloaded.contains(day: "2026-01-02", total: 1_200), "Remember acknowledged historical days after the app is restarted")
     precondition(!reloaded.contains(day: "2026-01-02", total: 1_750), "A corrected daily total must still upload")
     try reloaded.acknowledge([("2026-01-02", 1_750)])
     precondition(!reloaded.contains(day: "2026-01-02", total: 1_200), "Replace the old total only after acknowledgement")
     let isolated = try ClinicalStepCheckpoint(accountID: other, directory: directory)
     precondition(!isolated.contains(day: "2026-01-02", total: 1_750), "Do not share checkpoints between accounts")
     print("Step checkpoint tests passed: recall after restart, corrected days, and account isolation.")
 }
}
