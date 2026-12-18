class MutHexedNET extends HxMutator
    config(HexedMutators);

struct HxNTClassOverride
{
    var class<Weapon> TargetClass;
    var class<Weapon> NETClass;
};

const WARMUP_COUNT = 10;
const DELTA_TIME_ALPHA = 0.008;

var config float PingFrequency;
var config int LagCompensationLimit;
var config int ProjectileCompensationLimit;
var config int MaxCollisionCheckRate;
var config bool bForceStartFireRPCs;
var config float ForceStartFireThreshold;
var config int BASLocationTolerance;
var config float BASAngleTolerance;
var config int BASTemporalTolerance;
var config bool bClientSideCollisions;
var config float CSCSpatialTolerance;
var config int CSCTemporalTolerance;
var config bool bRubberbandingFix;
var config bool bLinkMeshes;

var const array<HxNTClassOverride> ClassOverrides;
var private array<HxNTPawnTracker> PawnTrackers;
var private HxNTPawnTracker PCC;
var private array<HxNTProjectileTracker> ProjectileTrackers;
var private float AvgDT;
var private float FwdTimeStep;
var private int TickCount;

event PostBeginPlay()
{
    Super.PostBeginPlay();
    if (!bDeleteMe && !bPendingDelete)
    {
        ApplyClassOverridesToMutators();
        if (bRubberbandingFix)
        {
            Level.Game.PlayerControllerClassName = string(class'HxNTPlayer');
        }
    }
}

function SetProperty(int Index, string Value)
{
    local HxNTClient Client;
    local int i;

    Super.SetProperty(Index, Value);
    if (Properties[Index].Name == "ProjectileCompensationLimit")
    {
        for (i = 0; i < Channels.Length; ++i)
        {
            Client = HxNTClient(Channels[i].GetClientReplicationInfo(UID));
            Client.SetProjectileCompensationLimit(Value);
        }
    }
}

function Tick(float DeltaTime)
{
    Super.Tick(DeltaTime);
    if (TickCount < WARMUP_COUNT)
    {
        ++TickCount;
        AvgDT = AvgDT + (DeltaTime - AvgDT) / TickCount;
    }
    else
    {
        AvgDT = AvgDT + (DeltaTime - AvgDT) * DELTA_TIME_ALPHA;
    }
    FwdTimeStep = FMax(1.0 / MaxCollisionCheckRate * Level.TimeDilation, AvgDT);
}

function bool MutatorIsAllowed()
{
    return Super.MutatorIsAllowed() && Level.NetMode != NM_Standalone;
}

function AddMutator(Mutator M)
{
    Super.AddMutator(M);
    if (M.DefaultWeaponName != "")
    {
        ApplyClassOverridesToMutator(M);
    }
}

function DriverEnteredVehicle(Vehicle V, Pawn P)
{
    local HxNTPawnTracker Tracker;

    Tracker = FindPawnTracker(P);
    if (Tracker != None && V != None)
    {
        Tracker.SetTracked(V);
    }
    Super.DriverEnteredVehicle(V, P);
}

function DriverLeftVehicle(Vehicle V, Pawn P)
{
    local HxNTPawnTracker Tracker;

    Tracker = FindPawnTracker(V);
    if (Tracker != None && P != None)
    {
        Tracker.SetTracked(P);
    }
    Super.DriverLeftVehicle(V, P);
}

function bool CheckReplacement(Actor Other, out byte bSuperRelevant)
{
    if (xPawn(Other) != None)
    {
        SpawnPawnTracker(xPawn(Other));
    }
    else if (xWeaponBase(Other) != None)
    {
        ApplyClassOverridesToWeaponBase(xWeaponBase(Other));
    }
    else if (WeaponPickup(Other) != None)
    {
        ApplyClassOverridesToWeaponPickup(WeaponPickup(Other));
    }
    else if (WeaponLocker(Other) != None)
    {
        ApplyClassOverridesToWeaponLocker(WeaponLocker(Other));
    }
    return Super.CheckReplacement(Other, bSuperRelevant);
}

function string GetInventoryClassOverride(string InventoryClassName)
{
    local int i;

    InventoryClassName = Super.GetInventoryClassOverride(InventoryClassName);
    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (InventoryClassName ~= string(ClassOverrides[i].TargetClass))
        {
            if (ClassOverrides[i].NETClass != None)
            {
                return string(ClassOverrides[i].NETClass);
            }
            break;
        }
    }
    return InventoryClassName;
}

function Rewind(float CompensationTime)
{
    local int i;

    for (i = PawnTrackers.Length - 1; i >= 0; --i)
    {
        if (PawnTrackers[i].Tracked == None)
        {
            PawnTrackers[i].Destroy();
            PawnTrackers.Remove(i, 1);
        }
        else
        {
            PawnTrackers[i].Rewind(CompensationTime);
        }
    }
    for (i = ProjectileTrackers.Length - 1; i >= 0; --i)
    {
        if (ProjectileTrackers[i] == None)
        {
            ProjectileTrackers.Remove(i, 1);
        }
        else
        {
            ProjectileTrackers[i].Rewind(CompensationTime);
        }
    }
}

function UndoRewind()
{
    local int i;

    for (i = PawnTrackers.Length - 1; i >= 0; --i)
    {
        if (PawnTrackers[i].Tracked == None)
        {
            PawnTrackers[i].Destroy();
            PawnTrackers.Remove(i, 1);
        }
        else
        {
            PawnTrackers[i].UndoRewind();
        }
    }
    for (i = ProjectileTrackers.Length - 1; i >= 0; --i)
    {
        if (ProjectileTrackers[i] == None)
        {
            ProjectileTrackers.Remove(i, 1);
        }
        else
        {
            ProjectileTrackers[i].UndoRewind();
        }
    }
}

function SpawnPawnTracker(Pawn P)
{
    local int i;

    i = PawnTrackers.Length;
    PawnTrackers[i] = Spawn(class'HxNTPawnTracker', Self);
    PawnTrackers[i].SetTracked(P);
    PrunePawnTrackers();
}

function HxNTPawnTracker FindPawnTracker(Pawn P)
{
    local int i;

    for (i = 0; i < PawnTrackers.Length; ++i)
    {
        if (P == PawnTrackers[i].Tracked)
        {
            return PawnTrackers[i];
        }
    }
    return None;
}

function PrunePawnTrackers()
{
    local int i;

    for (i = PawnTrackers.Length - 1; i >= 0; --i)
    {
        if (PawnTrackers[i].Tracked == None)
        {
            PawnTrackers[i].Destroy();
            PawnTrackers.Remove(i, 1);
        }
    }
}

function RegisterShockProjectile(HxNet_ShockProjectile P)
{
    local HxNTProjectileTracker Tracker;

    if (P != None)
    {
        Tracker = Spawn(class'HxNTProjectileTracker', Self);
        P.SetTracker(Tracker);
        ProjectileTrackers[ProjectileTrackers.Length] = Tracker;
    }
}

function RemoveProjectileTracker(HxNTProjectileTracker Tracker)
{
    local int i;

    for (i = 0; i < ProjectileTrackers.Length; ++i)
    {
        if (ProjectileTrackers[i] == Tracker)
        {
            ProjectileTrackers.Remove(i, 1);
            break;
        }
    }
}

function Actor RewoundTrace(Weapon Weapon,
                            out Vector HitLocation,
                            out Vector HitNormal,
                            Vector End,
                            Vector Start,
                            optional Vector Extent,
                            optional bool bHitInstigator,
                            optional out Vector PastLocation)
{
    local Actor Hit;
    local Actor Tracked;

    foreach TraceActors(class'Actor', Hit, HitLocation, HitNormal, End, Start, Extent)
    {
        if (Hit.IsA('HxNTPawnTracker'))
        {
            PastLocation = HitLocation;
            Tracked = HxNTPawnTracker(Hit).GetTracked(HitLocation);
            if (Tracked != None && (bHitInstigator || Tracked != Weapon.Instigator))
            {
                Hit = Tracked;
                break;
            }
        }
        else if (Hit.IsA('HxNTProjectileTracker'))
        {
            PastLocation = HitLocation;
            Hit = HxNTProjectileTracker(Hit).GetTracked(HitLocation);
            break;
        }
        else if ((Hit.bBlockActors || Hit.bProjTarget || Hit.bWorldGeometry) && !IsTracked(Hit))
        {
            PastLocation = HitLocation;
            break;
        }
    }
    return Hit;
}

function Actor RewoundTraceMatch(Weapon Weapon,
                                 out Vector HitLocation,
                                 out Vector HitNormal,
                                 Vector End,
                                 Vector Start,
                                 Actor Expected,
                                 optional out Vector PastLocation)
{
    local Actor Hit;
    local Actor Tracked;

    foreach TraceActors(class'Actor', Hit, HitLocation, HitNormal, End, Start)
    {
        if (Hit.IsA('HxNTPawnTracker'))
        {
            PastLocation = HitLocation;
            Tracked = HxNTPawnTracker(Hit).GetTracked(HitLocation);
            if (Tracked != None && Tracked != Weapon.Instigator
                && (Expected == Tracked || !CanBypassHit(Hit, End, Start, CSCSpatialTolerance)))
            {
                Hit = Tracked;
                break;
            }
        }
        else if (Hit.IsA('HxNTProjectileTracker'))
        {
            PastLocation = HitLocation;
            Tracked = HxNTProjectileTracker(Hit).GetTracked(HitLocation);
            if (Tracked != None
                && (Expected == Tracked || !CanBypassHit(Hit, End, Start, CSCSpatialTolerance)))
            {
                Hit = Tracked;
                break;
            }
        }
        else if ((Hit.bBlockActors || Hit.bProjTarget || Hit.bWorldGeometry) && !IsTracked(Hit))
        {
            PastLocation = HitLocation;
            break;
        }
    }
    return Hit;
}

function Actor ReconTrace(Weapon Weapon,
                          out Vector HitLocation,
                          out Vector HitNormal,
                          Vector End,
                          Vector Start,
                          float CompensationTime,
                          Actor Expected,
                          optional out Vector PastLocation)
{
    local Actor Hit;
    local Actor Other;
    local Vector SavedPastLocation;
    local Vector SavedHitLocation;
    local Vector SavedHitNormal;
    local float OlderTime;
    local float NewerTime;
    local float NewerLimit;
    local float OlderLimit;
    local float TimeStep;
    local int StepCount;
    local int i;

    Rewind(CompensationTime);
    Hit = RewoundTraceMatch(Weapon, HitLocation, HitNormal, End, Start, Expected, PastLocation);
    if (Hit != Expected
        && ((Expected != None && IsTracked(Expected)) || (Hit != None && IsTracked(Hit))))
    {
        SavedPastLocation = PastLocation;
        SavedHitLocation = HitLocation;
        SavedHitNormal = HitNormal;
        OlderLimit = CSCTemporalTolerance * Level.TimeDilation * 0.001;
        TimeStep = FMin(AvgDT, OlderLimit * 0.5);
        StepCount = int(OlderLimit / TimeStep) + 2;
        NewerLimit = FMax(CompensationTime - OlderLimit, 0.0);
        OlderLimit = FMin(CompensationTime + OlderLimit, GetCompensationLimit());
        OlderTime = CompensationTime;
        NewerTime = CompensationTime;
        for (i = 1; i < StepCount; ++i)
        {
            if (NewerTime > NewerLimit)
            {
                NewerTime = FMax(CompensationTime - i * TimeStep, NewerLimit);
                Rewind(NewerTime);
                Other = RewoundTraceMatch(
                    Weapon, HitLocation, HitNormal, End, Start, Expected, PastLocation);
                if (Other == Expected)
                {
                    return Other;
                }
            }
            if (OlderTime < OlderLimit)
            {
                OlderTime = FMin(CompensationTime + i * TimeStep, OlderLimit);
                Rewind(OlderTime);
                Other = RewoundTraceMatch(
                    Weapon, HitLocation, HitNormal, End, Start, Expected, PastLocation);
                if (Other == Expected)
                {
                    return Other;
                }
            }
        }
        PastLocation = SavedPastLocation;
        HitLocation = SavedHitLocation;
        HitNormal = SavedHitNormal;
        Rewind(CompensationTime);
    }
    return Hit;
}

// TODO: handle bSwitchToZeroCollision
function ForwardLinearProjectile(Weapon W, Projectile P, float CompensationTime)
{
    local Vector Extent;
    local Vector Start;
    local Vector HitLocation;
    local Vector HitNormal;
    local Actor Hit;
    local float RemainingTime;
    local float TimeStep;
    local float Counter;

    DisableCollision(P);
    Extent = P.GetCollisionExtent();
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        Counter += TimeStep;
        Start = P.Location;
        P.AutonomousPhysics(TimeStep);
        Rewind(RemainingTime);
        Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start, Extent);
        if (Hit != None)
        {
            P.SetLocation(HitLocation);
            break;
        }
        if (ForwardProjectileTimer(P, TimeStep, Counter))
        {
            Extent = P.GetCollisionExtent();
        }
    }
    UndoRewind();
    if (P != None)
    {
        ForwardProjectileLifeSpan(P, CompensationTime, Counter);
        RestoreCollision(P);
    }
}

function ForwardLinearProjectiles(Weapon W, array<Projectile> Projectiles, float CompensationTime)
{
    local Vector Extent;
    local Vector Start;
    local Vector HitLocation;
    local Vector HitNormal;
    local Actor Hit;
    local float RemainingTime;
    local float TimeStep;
    local array<float> Counters;
    local array<byte> Done;
    local int i;

    Done.Length = Projectiles.Length;
    Counters.Length = Projectiles.Length;
    for (i = 0; i < Projectiles.Length; ++i)
    {
        if (Projectiles[i] != None)
        {
            DisableCollision(Projectiles[i]);
        }
    }
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        for (i = 0; i < Projectiles.Length; ++i)
        {
            if (Done[i] == 1 || Projectiles[i] == None)
            {
                continue;
            }
            Extent = Projectiles[i].GetCollisionExtent();
            Start = Projectiles[i].Location;
            Projectiles[i].AutonomousPhysics(TimeStep);
            Rewind(RemainingTime);
            Hit = RewoundTrace(W, HitLocation, HitNormal, Projectiles[i].Location, Start, Extent);
            if (Hit != None)
            {
                if (Projectiles[i].IsA('RocketProj'))
                {
                    class'HxNet_RocketProj'.static.RemoveFromFlock(RocketProj(Projectiles[i]));
                }
                Projectiles[i].SetLocation(HitLocation);
                Done[i] = 1;
            }
        }
        for (i = 0; i < Projectiles.Length; ++i)
        {
            if (Done[i] == 0)
            {
                ForwardProjectileTimer(Projectiles[i], TimeStep, Counters[i]);
            }
        }
    }
    UndoRewind();
    for (i = 0; i < Projectiles.Length; ++i)
    {
        if (Projectiles[i] != None)
        {
            ForwardProjectileLifeSpan(Projectiles[i], CompensationTime, Counters[i]);
            RestoreCollision(Projectiles[i]);
        }
    }
}

// TODO: find a clean way to fix sliding on walls if hit is right outside the extrapolation range.
// Stupid native code uses the remaining movement delta to calculate a sliding movement instead of
// checking the Velocity vector (which would be zeroed out by HitWall).
function ForwardFallingProjectile(Weapon W,
                                  Projectile P,
                                  float CompensationTime,
                                  optional bool bSticky)
{
    local Vector Extent;
    local Vector Start;
    local Actor Hit;
    local Vector HitLocation;
    local Vector HitNormal;
    local float RemainingTime;
    local float TimeStep;
    local float Counter;

    DisableCollision(P);
    Extent = P.GetCollisionExtent();
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        Start = P.Location;
        P.AutonomousPhysics(TimeStep);
        Rewind(RemainingTime);
        Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start, Extent);
        if (Hit != None && P.bSwitchToZeroCollision
            && SwitchToZeroCollision(W, Hit, Start, HitLocation))
        {
            Extent = Vect(0, 0, 0);
            P.bSwitchToZeroCollision = false;
            P.ZeroCollider = Hit;
            Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start);
        }
        if (Hit != None)
        {
            P.SetLocation(HitLocation);
            break;
        }
        if (ForwardProjectileTimer(P, TimeStep, Counter))
        {
            Extent = P.GetCollisionExtent();
        }
    }
    UndoRewind();
    if (P != None)
    {
        ForwardProjectileLifeSpan(P, CompensationTime, Counter);
        RestoreCollision(P);
        if (P != None && bSticky && Hit != None && !Hit.IsA('Pawn') && !Hit.IsA('Projectile'))
        {
            P.HitWall(HitNormal, Hit);
        }
    }
}

function ForwardBouncingProjectile(Weapon W, Projectile P, float CompensationTime)
{
    local Vector Extent;
    local Vector Start;
    local Vector PreviousVelocity;
    local Actor Hit;
    local Vector HitLocation;
    local Vector HitNormal;
    local float RemainingTime;
    local float TimeStep;
    local float Counter;
    local bool bHitInstigator;

    DisableCollision(P);
    Extent = P.GetCollisionExtent();
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        Start = P.Location;
        PreviousVelocity = P.Velocity;
        P.AutonomousPhysics(TimeStep);
        Rewind(RemainingTime);
        Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start, Extent, bHitInstigator);
        if (Hit != None)
        {
            if (!Hit.IsA('Pawn'))
            {
                UndoRewind();
                P.SetLocation(Start);
                RestoreCollision(P);
                if (P != None)
                {
                    P.Velocity = PreviousVelocity;
                    P.AutonomousPhysics(TimeStep);
                }
                if (P == None || P.bDeleteMe)
                {
                    break;
                }
                DisableCollision(P);
            }
            else
            {
                P.SetLocation(HitLocation);
                break;
            }
            bHitInstigator = true;
        }
        if (ForwardProjectileTimer(P, TimeStep, Counter))
        {
            Extent = P.GetCollisionExtent();
        }
    }
    UndoRewind();
    if (P != None)
    {
        ForwardProjectileLifeSpan(P, CompensationTime, Counter);
        RestoreCollision(P);
    }
}

function ApplyClassOverridesToMutators()
{
    local Mutator M;

    for (M = Level.Game.BaseMutator; M != None; M = M.NextMutator)
    {
        if (M.DefaultWeaponName != "")
        {
            ApplyClassOverridesToMutator(M);
        }
    }
}

function ApplyClassOverridesToMutator(Mutator M)
{
    local int i;

    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (M.DefaultWeaponName ~= string(ClassOverrides[i].TargetClass))
        {
            if (ClassOverrides[i].NETClass != None)
            {
                M.DefaultWeaponName = string(ClassOverrides[i].NETClass);
                if (M.DefaultWeapon != None)
                {
                    M.DefaultWeapon = class<Weapon>(
                        DynamicLoadObject(M.DefaultWeaponName, class'Class'));
                }
                if (MutInstaGib(M) != None)
                {
                    MutInstaGib(M).WeaponName = ClassOverrides[i].NETClass.Name;
                    MutInstaGib(M).WeaponString = M.DefaultWeaponName;
                }
            }
            break;
        }
    }
}

function ApplyClassOverridesToWeaponBase(xWeaponBase B)
{
    local int i;

    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (B.WeaponType == ClassOverrides[i].TargetClass)
        {
            if (ClassOverrides[i].NETClass != None)
            {
                B.WeaponType = ClassOverrides[i].NETClass;
            }
            break;
        }
    }
}

function ApplyClassOverridesToWeaponPickup(WeaponPickup P)
{
    local int i;

    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (P.InventoryType == ClassOverrides[i].TargetClass)
        {
            if (ClassOverrides[i].NETClass != None)
            {
                P.InventoryType = ClassOverrides[i].NETClass;
            }
            break;
        }
    }
}

function ApplyClassOverridesToWeaponLocker(WeaponLocker L)
{
    local int i;
    local int j;

    for (i = 0; i < L.Weapons.Length; ++i)
    {
        for (j = 0; j < ClassOverrides.Length; ++j)
        {
            if (L.Weapons[i].WeaponClass == ClassOverrides[j].TargetClass)
            {
                if (ClassOverrides[j].NETClass != None)
                {
                    L.Weapons[i].WeaponClass = ClassOverrides[j].NETClass;
                }
                break;
            }
        }
    }
}

final function float GetAverageDeltaTime()
{
    return AvgDT;
}

final function float GetCompensationLimit()
{
    return LagCompensationLimit * Level.TimeDilation * 0.001;
}

final function bool WantsStopFire(float FireInterval)
{
    return bForceStartFireRPCs && FireInterval >= ForceStartFireThreshold;
}

final function bool IsReasonableBAS(Pawn Instigator,
                                    Vector BASStart,
                                    Rotator BASAim,
                                    Vector CurrentStart,
                                    Rotator CurrentAim)
{
    local HxNTPawnTracker Tracker;
    local Vector Diff;
    local Vector BASDir;
    local float SpaceToleranceSq;
    local float TimeTolerance;
    local bool bAimOk;

    Diff = BASStart - CurrentStart;
    SpaceToleranceSq = BASLocationTolerance * BASLocationTolerance;
    BASDir = Vector(BASAim);
    bAimOk = BASDir dot Vector(CurrentAim) >= BASAngleTolerance;
    if  (bAimOk && Diff dot Diff <= SpaceToleranceSq)
    {
        return true;
    }
    if (Instigator != None)
    {
        TimeTolerance =
            FMin(BASTemporalTolerance, LagCompensationLimit * 0.5) * Level.TimeDilation * 0.001;
        if (bAimOk && IsReasonableFutureLocation(Instigator, Diff, SpaceToleranceSq, TimeTolerance))
        {
            return true;
        }
        Tracker = FindPawnTracker(Instigator);
        if (Tracker != None)
        {
            return Tracker.IsReasonableBAS(
                Diff + Instigator.Location,
                BASDir,
                SpaceToleranceSq,
                BASAngleTolerance,
                TimeTolerance);
        }
    }
    return false;
}

static final function bool IsReasonableFutureLocation(Pawn Instigator,
                                                      Vector Diff,
                                                      float SpaceToleranceSq,
                                                      float TimeTolerance)
{
    local Vector Delta;
    local Vector Accel;
    local float DeltaSizeSq;

    Accel = Instigator.Acceleration;
    if (Instigator.Physics == PHYS_Falling && Instigator.PhysicsVolume != None)
    {
        Accel += Instigator.PhysicsVolume.Gravity;
    }
    Delta = (Instigator.Velocity * TimeTolerance) + (0.5 * Accel * TimeTolerance * TimeTolerance);
    DeltaSizeSq = Delta dot Delta;
    if (DeltaSizeSq > 0)
    {
        Diff -= Delta * FClamp((Diff dot Delta) / DeltaSizeSq, 0.0, 1.0);
        return Diff dot Diff <= SpaceToleranceSq;
    }
    return false;
}

static final function bool IsTracked(Actor A)
{
    return A.IsA('xPawn') || (A.IsA('Vehicle') && Vehicle(A).Driver != None)
        || A.IsA('HxNet_ShockProjectile');
}

static final function DisableCollision(Actor A)
{
    A.bCollideWorld = false;
    A.SetCollision(false, false);
}

static final function RestoreCollision(Actor A)
{
    if (A != None)
    {
        A.bCollideWorld = A.default.bCollideWorld;
        A.SetCollision(A.default.bCollideActors, A.default.bBlockActors);
    }
}

static final function ForwardProjectileLifeSpan(Projectile P, float CompensationTime, float Counter)
{
    // TODO: This right here is one of the arguments for forwarding only half ping.
    // We subtract half ping from the life-span instead of full ping because the server did a full
    // ping forward + the natural delay of half ping for the projectile to reach the client.
    // So we're effectively forwarding space by full ping and time by half ping.
    CompensationTime = CompensationTime / 2.0;
    if (P.LifeSpan > 0.0)
    {
        P.LifeSpan = FMax(FMin(0.05, P.LifeSpan), P.LifeSpan - CompensationTime);
    }
    if (P.TimerRate > 0.0 && !P.bTimerLoop)
    {
        P.SetTimer(P.TimerRate - Counter, false);
    }
}

static final function bool ForwardProjectileTimer(Projectile P, float TimeStep, out float Counter)
{
    if (P.TimerRate > 0.0)
    {
        Counter += TimeStep;
        if (Counter >= P.TimerRate)
        {
            P.Timer();
            Counter = 0.0;
            if (!P.bTimerLoop || P.TimerRate == 0.0)
            {
                P.SetTimer(0.0, false);
            }
            return true;
        }
    }
    return false;
}

static final function bool SwitchToZeroCollision(Weapon W, Actor Hit, Vector Start, Vector End)
{
    local Actor OtherHit;
    local Vector HitLocation;
    local Vector HitNormal;
    local Vector Range;

    if (Hit.bBlockZeroExtentTraces
        && (Hit.StaticMesh == None
            || (StaticMeshActor(Hit) != None && !StaticMeshActor(Hit).bExactProjectileCollision)))
    {
        return false;
    }
    Range = Normal(Start - End) * 100.0;
    OtherHit = W.Trace(HitLocation, HitNormal, Start + Range, End, true);
    if (OtherHit == None)
    {
        OtherHit = W.Trace(HitLocation, HitNormal, End, Start + Range, true);
    }
    else
    {
        OtherHit = W.Trace(HitLocation, HitNormal, End, HitLocation, true);
    }
    return OtherHit == None;
}

static final function bool CanBypassHit(Actor Hit, Vector End, Vector Start, float Tolerance)
{
    local Vector ActorDir;
    local Vector Dir;
    local float ShrunkRadius;
    local float ShrunkHeight;
    local float ClosestAlpha;
    local float MinAlpha;
    local float MaxAlpha;
    local float BottomAlpha;
    local float TopAlpha;
    local float InvZ;
    local float SizeSq;

    if (!Hit.bUseCylinderCollision)
    {
        return false;
    }
    ShrunkRadius = Hit.CollisionRadius - Tolerance;
    ShrunkHeight = Hit.CollisionHeight - Tolerance;
    if (ShrunkRadius <= 0.0 || ShrunkHeight <= 0.0)
    {
        return true;
    }
    ActorDir = Hit.Location - Start;
    Dir = End - Start;
    MinAlpha = 0.0;
    MaxAlpha = 1.0;
    if (Dir.Z ~= 0.0)
    {
        if (Abs(ActorDir.Z) >= ShrunkHeight)
        {
            return true;
        }
    }
    else
    {
        InvZ = 1.0 / Dir.Z;
        BottomAlpha = (ActorDir.Z - ShrunkHeight) * InvZ;
        TopAlpha = (ActorDir.Z + ShrunkHeight) * InvZ;
        if (BottomAlpha > TopAlpha)
        {
            MinAlpha = FMax(MinAlpha, TopAlpha);
            MaxAlpha = FMin(MaxAlpha, BottomAlpha);
        }
        else
        {
            MinAlpha = FMax(MinAlpha, BottomAlpha);
            MaxAlpha = FMin(MaxAlpha, TopAlpha);
        }
        if (MinAlpha >= MaxAlpha)
        {
            return true;
        }
    }
    SizeSq = Dir.X * Dir.X + Dir.Y * Dir.Y;
    if (!(SizeSq ~= 0.0))
    {
        ClosestAlpha = FClamp(
            (ActorDir.X * Dir.X + ActorDir.Y * Dir.Y) / SizeSq, MinAlpha, MaxAlpha);
        ActorDir.X -= Dir.X * ClosestAlpha;
        ActorDir.Y -= Dir.Y * ClosestAlpha;
    }
    return ActorDir.X * ActorDir.X + ActorDir.Y * ActorDir.Y >= ShrunkRadius * ShrunkRadius;
}

static final function Vector GetClearance(Vector HitNormal,
                                          Vector Direction,
                                          float Clearance,
                                          float Limit)
{
    local float Ratio;

    Ratio = Abs(Direction Dot HitNormal);
    Limit = 1 / Limit;
    if (Ratio < Limit)
    {
        return Direction * Limit;
    }
    return Direction * (Clearance / Ratio);
}

defaultproperties
{
    FriendlyName="HexedNET %TAG%"
    Description="Provides lag compensation for official weapons."
    bAddToServerPackages=true
    QualifiedName="HexedNET"
    ClientReplicationInfoClass=class'HxNTClient'
    Properties(0)=(Name="PingFrequency",Type=HX_PROPERTY_Float,LowerLimit="0.5",UpperLimit="20.0")
    Properties(1)=(Name="LagCompensationLimit",Type=HX_PROPERTY_Int,LowerLimit="50",UpperLimit="500")
    Properties(2)=(Name="ProjectileCompensationLimit",Type=HX_PROPERTY_Int,LowerLimit="50",UpperLimit="500")
    Properties(3)=(Name="MaxCollisionCheckRate",Type=HX_PROPERTY_Int,LowerLimit="25",UpperLimit="200")
    Properties(4)=(Name="bForceStartFireRPCs",Type=HX_PROPERTY_Bool)
    Properties(5)=(Name="ForceStartFireThreshold",Type=HX_PROPERTY_Float,LowerLimit="0.0",UpperLimit="1.0")
    Properties(6)=(Name="BASLocationTolerance",Type=HX_PROPERTY_Float,LowerLimit="0.0",UpperLimit="50.0")
    Properties(7)=(Name="BASAngleTolerance",Type=HX_PROPERTY_Float,LowerLimit="-1.0",UpperLimit="1.0")
    Properties(8)=(Name="BASTemporalTolerance",Type=HX_PROPERTY_Int,LowerLimit="0",UpperLimit="250")
    Properties(9)=(Name="bClientSideCollisions",Type=HX_PROPERTY_Bool)
    Properties(10)=(Name="CSCSpatialTolerance",Type=HX_PROPERTY_Float,LowerLimit="0.0",UpperLimit="50.0")
    Properties(11)=(Name="CSCTemporalTolerance",Type=HX_PROPERTY_Int,LowerLimit="0",UpperLimit="500")
    Properties(12)=(Name="bRubberbandingFix",Type=HX_PROPERTY_Bool)
    Properties(13)=(Name="bLinkMeshes",Type=HX_PROPERTY_Bool)
    DisplayInfo(0)=(Caption="Ping Frequency",Hint="Frequency to send ping packets (pings/second).",Step="0.25",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(1)=(Caption="Lag Compensation Limit",Hint="Global lag compensation limit (in milliseconds).",Step="10",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_Medium)
    DisplayInfo(2)=(Caption="Projectile Compensation Limit",Hint="Projectile-specific lag compensation limit (in milliseconds).",Step="10",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_Medium)
    DisplayInfo(3)=(Caption="Max. Collision Check Rate",Hint="Maximum rate to check for projectile collisions during server-side forwarding. The actual rate is the minimum between this value and the server's tick rate.",Step="5",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(4)=(Caption="Force Start Fire RPCs",Hint="Force a new start fire RPC for every shot while holding the fire button. If disabled, BAS and CSC are only applied to the first shot while holding fire.",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(5)=(Caption="Force Start Fire Threshold",Hint="Disable force start fire RPCs for fire modes that have a fire interval (in seconds) lower than this value.",Dependency="bForceStartFireRPCs",Step="0.05",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(6)=(Section="Boosted Aim Synchronization (BAS)",Caption="Location Tolerance",Hint="Maximum acceptable difference (in unreal units) between BAS location and server location.",Step="0.5",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(7)=(Section="Boosted Aim Synchronization (BAS)",Caption="Angle Tolerance",Hint="Minimum aim alignment (dot product) required between BAS rotation and server rotation (-1.0 = unrestrained, 0.0 = 90 degrees, 1.0 = perfectly aligned).",Step="0.25",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(8)=(Section="Boosted Aim Synchronization (BAS)",Caption="Temporal Tolerance",Hint="Time window (in milliseconds) to validate BAS locations. This value is capped by half the lag compensation limit.",Step="10",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(9)=(Section="Client-Side Collisions (CSC)",Caption="Evaluate Client-Side Collisions",Hint="Execute client-side collision detection for hitscan weapons and send the result to the server. The server decides if the collision is valid.",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_Medium)
    DisplayInfo(10)=(Section="Client-Side Collisions (CSC)",Caption="Spatial Tolerance",Hint="Maximum acceptable location difference (in unreal units) when validating client-side collisions.",Dependency="bClientSideCollisions",Step="0.5",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(11)=(Section="Client-Side Collisions (CSC)",Caption="Temporal Tolerance",Hint="Time window (in milliseconds) to validate client-side collisions.",Dependency="bClientSideCollisions",Step="1",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(12)=(Section="Miscellaneous",Caption="Backport Rubberbanding Fix",Hint="Backport OldUnreal's rubberbanding fix. Applied on restart/map change.",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    DisplayInfo(13)=(Section="Miscellaneous",Caption="Link Meshes",Hint="Link meshes for collision detection. Disable this if experiencing crashes.",bMPOnly=true,bAdvanced=true,Verbosity=HX_VERB_High)
    ConfigClasses(0)=class'HxNetcodeConfig'
    Priority=64
    ClassOverrides(0)=(TargetClass=class'AssaultRifle',NETClass=class'HxNet_AssaultRifle')
    ClassOverrides(1)=(TargetClass=class'BioRifle',NETClass=class'HxNet_BioRifle')
    ClassOverrides(2)=(TargetClass=class'ShockRifle',NETClass=class'HxNet_ShockRifle')
    ClassOverrides(3)=(TargetClass=class'LinkGun',NETClass=class'HxNet_LinkGun')
    ClassOverrides(4)=(TargetClass=class'MiniGun',NETClass=class'HxNet_MiniGun')
    ClassOverrides(5)=(TargetClass=class'FlakCannon',NETClass=class'HxNet_FlakCannon')
    ClassOverrides(6)=(TargetClass=class'RocketLauncher',NETClass=class'HxNet_RocketLauncher')
    ClassOverrides(7)=(TargetClass=class'SniperRifle',NETClass=class'HxNet_SniperRifle')
    ClassOverrides(8)=(TargetClass=class'ClassicSniperRifle',NETClass=class'HxNet_ClassicSniperRifle')
    ClassOverrides(9)=(TargetClass=class'SuperShockRifle',NETClass=class'HxNet_SuperShockRifle')
    ClassOverrides(10)=(TargetClass=class'ZoomSuperShockRifle',NETClass=class'HxNet_ZoomSuperShockRifle')
    ClassOverrides(11)=(TargetClass=class'HxSuperShockRifle',NETClass=class'HxNet_HxSuperShockRifle')
    ClassOverrides(12)=(TargetClass=class'HxZoomSuperShockRifle',NETClass=class'HxNet_HxZoomSuperShockRifle')
    PingFrequency=2.0
    LagCompensationLimit=300
    ProjectileCompensationLimit=125
    MaxCollisionCheckRate=90
    bForceStartFireRPCs=true
    ForceStartFireThreshold=0.1
    BASLocationTolerance=36.0
    BASAngleTolerance=-0.5
    BASTemporalTolerance=50
    bClientSideCollisions=true
    CSCSpatialTolerance=3.0
    CSCTemporalTolerance=50
    bRubberbandingFix=false
    bLinkMeshes=true
}
