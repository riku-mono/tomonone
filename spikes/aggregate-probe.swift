import CoreAudio
import AudioToolbox
import Foundation
func addr(_ s: AudioObjectPropertySelector,_ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)->AudioObjectPropertyAddress{ .init(mSelector:s,mScope:sc,mElement:kAudioObjectPropertyElementMain)}
func str(_ d:AudioObjectID,_ s:AudioObjectPropertySelector)->String{ var a=addr(s); var v:Unmanaged<CFString>?; var n=UInt32(MemoryLayout<CFString?>.size); let e=AudioObjectGetPropertyData(d,&a,0,nil,&n,&v); return e==0 ? (v?.takeRetainedValue() as String? ?? "nil") : "err\(e)"}
func vol(_ d:AudioObjectID){ for (n,s) in [("virtualMain",kAudioHardwareServiceDeviceProperty_VirtualMainVolume),("scalar",kAudioDevicePropertyVolumeScalar),("mute",kAudioDevicePropertyMute)] { var a=addr(s,kAudioObjectPropertyScopeOutput); var w:DarwinBoolean=false; let h=AudioObjectHasProperty(d,&a); let e=AudioObjectIsPropertySettable(d,&a,&w); print("  ",n,"has",h,"settable",w.boolValue,"st",e)}}
var a=addr(kAudioHardwarePropertyDefaultOutputDevice); var d=AudioObjectID(0); var n=UInt32(4)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&n,&d)
let uid=str(d,kAudioDevicePropertyDeviceUID); print("default",str(d,kAudioObjectPropertyName),uid); vol(d)
// private: visible to this process only, vanishes on exit; default output is not touched
let desc:[String:Any]=[kAudioAggregateDeviceNameKey:"probe",kAudioAggregateDeviceUIDKey:"probe.\(UUID().uuidString)",kAudioAggregateDeviceIsPrivateKey:1,kAudioAggregateDeviceIsStackedKey:1,kAudioAggregateDeviceMainSubDeviceKey:uid,kAudioAggregateDeviceSubDeviceListKey:[[kAudioSubDeviceUIDKey:uid,kAudioSubDeviceDriftCompensationKey:0]]]
var g=AudioObjectID(0); print("create",AudioHardwareCreateAggregateDevice(desc as CFDictionary,&g),g)
Thread.sleep(forTimeInterval:0.5); vol(g); print("destroy",AudioHardwareDestroyAggregateDevice(g))
