class HxNet_SniperRifle extends SniperRifle
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

replication
{
    reliable if (Role < Role_Authority)
        ServerStartFireBAS, ServerStartFireCSC;
}

simulated event ClientStartFire(int Mode)
{
    local HxNTWeapon.HxBAS BAS;
    local Actor ExpectedHit;

    if (Mode == 1)
    {
        Super.ClientStartFire(Mode);
    }
    else if (!Pawn(Owner).Controller.IsInState('GameEnded')
        && !Pawn(Owner).Controller.IsInState('RoundEnded')
        && StartFire(Mode) && Role < ROLE_Authority)
    {
        switch (HxNet_SniperFire(FireMode[Mode]).PrepareStartFire(BAS, ExpectedHit))
        {
            case HX_NT_StartFire:
                ServerStartFire(Mode);
                break;
            case HX_NT_StartFireBAS:
                ServerStartFireBAS(Mode, BAS);
                break;
            case HX_NT_StartFireCSC:
                ServerStartFireCSC(Mode, BAS, ExpectedHit);
                break;
            default:
                Warn(Class$":"@FireMode[Mode].Class@"requested an unsupported StartFire RPC!");
                ServerStartFire(Mode);
                break;
        }
    }
}

function ServerStartFireBAS(byte Mode, HxNTWeapon.HxBAS BAS)
{
    ServerStartFire(Mode);
    HxNet_SniperFire(FireMode[Mode]).ApplyBAS(BAS);
}

function ServerStartFireCSC(byte Mode, HxNTWeapon.HxBAS BAS, Actor ExpectedHit)
{
    ServerStartFire(Mode);
    HxNet_SniperFire(FireMode[Mode]).ApplyBAS(BAS);
    HxNet_SniperFire(FireMode[Mode]).ApplyCSC(ExpectedHit);
}

simulated function bool StartFire(int Mode)
{
    local float MaxDelay;

    MaxDelay = Level.TimeSeconds - FireMode[Mode].NextFireTime;
    if (Super.StartFire(Mode))
    {
        if (Role < ROLE_Authority)
        {
            FireMode[Mode].bIsFiring =
                FireMode[Mode].NextFireTime <= Level.TimeSeconds + FireMode[Mode].PreFireTime;
        }
        else if (HxNet_SniperFire(FireMode[Mode]) != None)
        {
            HxNet_SniperFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_SniperFire'
}
