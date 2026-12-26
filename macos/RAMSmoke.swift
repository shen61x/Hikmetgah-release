import Foundation
@main struct RAMSmoke {
 static func main() {
   func check(_ seconds:Double,_ minutes:Int=15,_ critical:Bool=false,_ enabled:Bool=true,_ owned:Bool=true,_ busy:Bool=false) -> RAMPolicy.Reason? {
    RAMPolicy.release(owned:owned,busy:busy,idle:seconds,minutes:minutes,critical:critical,pressureEnabled:enabled)
   }
   for m in [5,15,30,60] {
      precondition(check(Double(m*60-1),m)==nil)
      precondition(check(Double(m*60),m) == .timer)
   }
   precondition(check(29,0,true)==nil)
   precondition(check(30,0,true) == .critical)
   precondition(check(5000,0,true,false)==nil)
   precondition(check(5000,15,true,true,false)==nil)
   precondition(check(5000,15,true,true,true,true)==nil)
   precondition(check(5000,0)==nil)
   print("PASS idle boundaries, critical pressure, disabled, busy, unmanaged")
 }
}
