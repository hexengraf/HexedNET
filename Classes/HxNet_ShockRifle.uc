class HxNet_ShockRifle extends ShockRifle
    config(HexedCache)
    DependsOn(HxNTWeapon)
    HideDropDown
    CacheExempt;

var private HxNTClient Client;

replication
{
    reliable if (Role < ROLE_Authority)
        ServerStartFireBAS, ServerStartFireBASRecon;
}

simulated function bool WantsLagCompensation()
{
    return class'HxNTWeapon'.static.ValidateClient(Level, Instigator, Client)
        && Client.WantsLagCompensation();
}

simulated event ClientStartFire(int Mode)
{
    local HxNTWeapon.HxBAS BAS;
    local Actor ClientHit;

    if (!Pawn(Owner).Controller.IsInState('GameEnded')
        && !Pawn(Owner).Controller.IsInState('RoundEnded')
        && StartFire(Mode) && Role < ROLE_Authority)
    {
        if (WantsLagCompensation())
        {
            if (HxNet_ShockBeamFire(FireMode[Mode]) != None)
            {
                if (HxNet_ShockBeamFire(FireMode[Mode]).PrepareBAS(BAS, ClientHit))
                {
                    ServerStartFireBASRecon(Mode, BAS, ClientHit);
                }
                else
                {
                    ServerStartFireBAS(Mode, BAS);
                }
            }
            else
            {
                HxNet_ShockProjFire(FireMode[Mode]).PrepareBAS(BAS);
                ServerStartFireBAS(Mode, BAS);
            }
        }
        else
        {
            ServerStartFire(Mode);
        }
    }
}

function ServerStartFireBAS(byte Mode, HxNTWeapon.HxBAS BAS)
{
    ServerStartFire(Mode);
    if (HxNet_ShockBeamFire(FireMode[Mode]) != None)
    {
        HxNet_ShockBeamFire(FireMode[Mode]).ApplyBAS(BAS);
    }
    else
    {
        HxNet_ShockProjFire(FireMode[Mode]).ApplyBAS(BAS);
    }
}

function ServerStartFireBASRecon(byte Mode, HxNTWeapon.HxBAS BAS, Actor ClientHit)
{
    ServerStartFire(Mode);
    HxNet_ShockBeamFire(FireMode[Mode]).ApplyBAS(BAS, ClientHit, true);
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
        else if (HxNet_ShockBeamFire(FireMode[Mode]) != None)
        {
            HxNet_ShockBeamFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        else
        {
            HxNet_ShockProjFire(FireMode[Mode]).SynchronizeFireTime(MaxDelay);
        }
        return FireMode[Mode].bIsFiring;
    }
    return false;
}

defaultproperties
{
    FireModeClass(0)=class'HxNet_ShockBeamFire'
    FireModeClass(1)=class'HxNet_ShockProjFire'
}
