class HxNTWeapon extends Weapon
    abstract;

struct HxBAS
{
    var float Timestamp;
    var float X;
    var float Y;
    var float Z;
    var int Aim;
};

enum EHxNTFireType
{
    HX_NT_StartFire,
    HX_NT_StartFireBAS,
    HX_NT_StartFireCSC,
    HX_NT_StartFireSYN,
};

static final function LoadDefaultConfig(Weapon W, class<Weapon> BaseClass, bool bClearConfig)
{
    if (bClearConfig)
    {
        W.ClearConfig();
    }
    W.default.ExchangeFireModes = BaseClass.default.ExchangeFireModes;
    W.ExchangeFireModes = W.default.ExchangeFireModes;
    W.default.Priority = BaseClass.default.Priority;
    W.Priority = W.default.Priority;
    W.default.CustomCrosshair = BaseClass.default.CustomCrosshair;
    W.CustomCrosshair = W.default.CustomCrosshair;
    W.default.CustomCrosshairColor = BaseClass.default.CustomCrosshairColor;
    W.CustomCrosshairColor = W.default.CustomCrosshairColor;
    W.default.CustomCrosshairScale = BaseClass.default.CustomCrosshairScale;
    W.CustomCrosshairScale = W.default.CustomCrosshairScale;
    W.default.CustomCrosshairTextureName = BaseClass.default.CustomCrosshairTextureName;
    W.CustomCrosshairTextureName = W.default.CustomCrosshairTextureName;
}

static final function bool ValidateClient(LevelInfo Level,
                                          Pawn Instigator,
                                          out HxNTClient Client,
                                          optional out MutHexedNET HexedNET)
{
    if (Client != None)
    {
        return true;
    }
    if (Level.NetMode == NM_Client)
    {
        foreach Level.DynamicActors(class'HxNTClient', Client) break;
    }
    else
    {
        if (Instigator == None || PlayerController(Instigator.Controller) == None)
        {
            return false;
        }
        if (HexedNET == None)
        {
            foreach Level.DynamicActors(class'MutHexedNET', HexedNET) break;
        }
        if (HexedNET != None)
        {
            Client = HxNTClient(HexedNET.GetClientReplicationInfo(
                PlayerController(Instigator.Controller)));
        }
    }
    return Client != None;
}

// This function fixes a bug from the stock logic. Weapon.StartFire only updates the NextFireTime
// with the alternate mode when bModeExclusive = true after having already set bIsFiring to true,
// and it doesn't recheck it. The bModeExclusive check and NextFireTime update should happen before
// calling ReadyToFire. Since we can't easily fix something on the base Weapon class, the best we
// can do is to fix bIsFiring here after StartFire executed.
static final function bool FixExclusiveModeSwitch(Weapon W, int Mode, bool bFire)
{
    local int AltMode;

    AltMode = int(Mode == 0);
    if (bFire && W.FireMode[AltMode].bModeExclusive)
    {
        bFire = W.FireMode[Mode].NextFireTime <= W.Level.TimeSeconds + W.FireMode[Mode].PreFireTime;
        W.FireMode[Mode].bIsFiring = bFire;
    }
    return bFire;
}

static final function InstantFireTrace(MutHexedNET HexedNET,
                                       InstantFire WF,
                                       Vector Start,
                                       Rotator Dir,
                                       float CompensationTime,
                                       optional Actor ExpectedHit,
                                       optional bool bUseCSC)
{
    local Vector X;
    local Vector End;
    local Vector HitLocation;
    local Vector HitNormal;
    local Vector RefNormal;
    local Actor Hit;
    local int Damage;
    local bool bRewind;
    local bool bDoReflect;
    local int ReflectNum;

    WF.MaxRange();
    ReflectNum = 0;
    bRewind = HexedNET != None;
    while (true)
    {
        bDoReflect = false;
        X = Vector(Dir);
        End = Start + WF.TraceRange * X;
        if (bRewind)
        {
            if (bUseCSC)
            {
                Hit = HexedNET.ReconTrace(
                    WF.Weapon, HitLocation, HitNormal, End, Start, CompensationTime, ExpectedHit);
            }
            else
            {
                HexedNET.Rewind(CompensationTime);
                Hit = HexedNET.RewoundTrace(WF.Weapon, HitLocation, HitNormal, End, Start);
            }
            HexedNET.UndoRewind();
            bRewind = false;
        }
        else
        {
            Hit = WF.Weapon.Trace(HitLocation, HitNormal, End, Start, true);
        }
        // TODO: is it safe to call UpdateHit in NM_Clients?
        if (Hit != None && (Hit != WF.Instigator || ReflectNum > 0))
        {
            // TODO: shield gun in the past
            if (WF.bReflective && Hit.IsA('xPawn')
                && xPawn(Hit).CheckReflect(HitLocation, RefNormal, WF.DamageMin * 0.25))
            {
                bDoReflect = true;
                HitNormal = Vect(0, 0, 0);
            }
            else if (!Hit.bWorldGeometry)
            {
                if (Hit.IsA('Vehicle')
                    || (!Hit.IsA('Pawn') && !Hit.IsA('HitScanBlockingVolume')))
                {
                    WeaponAttachment(WF.Weapon.ThirdPersonActor).UpdateHit(
                        Hit, HitLocation, HitNormal);
                }
                if (WF.Level.NetMode != NM_Client)
                {
                    Damage = WF.DamageMin;
                    if (WF.DamageMin != WF.DamageMax && FRand() > 0.5)
                    {
                        Damage += Rand(1 + WF.DamageMax - WF.DamageMin);
                    }
                    Damage = Damage * WF.DamageAtten;
                    Hit.TakeDamage(
                        Damage, WF.Instigator, HitLocation, WF.Momentum * X, WF.DamageType);
                }
                HitNormal = Vect(0, 0, 0);
            }
            else if (WeaponAttachment(WF.Weapon.ThirdPersonActor) != None)
            {
                WeaponAttachment(WF.Weapon.ThirdPersonActor).UpdateHit(Hit, HitLocation, HitNormal);
            }
        }
        else
        {
            HitLocation = End;
            HitNormal = Vect(0, 0, 0);
            WeaponAttachment(WF.Weapon.ThirdPersonActor).UpdateHit(Hit, HitLocation, HitNormal);
        }
        WF.SpawnBeamEffect(Start, Dir, HitLocation, HitNormal, ReflectNum);
        if (WF.Level.NetMode != NM_Client && bDoReflect && ++ReflectNum < 4)
        {
            Start = HitLocation;
            Dir = Rotator(RefNormal);
        }
        else
        {
            break;
        }
    }
}

defaultproperties
{
}
