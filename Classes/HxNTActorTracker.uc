class HxNTActorTracker extends Actor
    abstract;

function Rewind(float CompensationTime);
function bool SoftRewind(float CompensationTime);
function UndoRewind();
function SetTracked(Actor T);
function Actor GetTracked(out Vector HitLocation);

final function bool CanHit(float CompensationTime,
                           out Vector HitLocation,
                           out Vector HitNormal,
                           Vector End,
                           Vector Start)
{
    return SoftRewind(CompensationTime) && TraceThisActor(HitLocation, HitNormal, End, Start);
}

defaultproperties
{
    RemoteRole=ROLE_None
    Physics=PHYS_None
    bCollideActors=false
    bCollideWorld=false
    bBlockActors=false
    bBlockPlayers=false
    bProjTarget=false
    bBlockProjectiles=false
    bDisturbFluidSurface=false
    bCanBeDamaged=false
    bAcceptsProjectors=false
    bCanTeleport=false
    bHidden=true
}
