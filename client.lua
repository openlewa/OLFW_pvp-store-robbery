local robbery = nil
local lastRobberyEndedAt = 0

local function notify(msg, ntype)
    if GetResourceState('nd-pvp-bridge') == 'started' then
        exports['nd-pvp-bridge']:Notify(msg, ntype or 'inform')
        return
    end
    BeginTextCommandThefeedDisplay('STRING')
    AddTextComponentSubstringPlayerName(msg)
    EndTextCommandThefeedDisplayTicker(false, false)
end

local function nearestStore(coords)
    local best, bestDist = nil, Config.StoreRadiusMetres or 30.0
    for i = 1, #Config.Stores do
        local store = Config.Stores[i]
        local dist = #(coords - store)
        if dist <= bestDist then
            best = store
            bestDist = dist
        end
    end
    return best
end

local function aimingAtClerk(playerPed)
    if not IsPlayerFreeAiming(PlayerId()) then
        return false
    end
    local aiming, entity = GetEntityPlayerIsFreeAimingAt(PlayerId())
    if not aiming or entity == 0 or not IsEntityAPed(entity) then
        return false
    end
    if IsPedAPlayer(entity) then
        return false
    end
    local model = GetEntityModel(entity)
    return model == `mp_m_shopkeep_01` or model == `s_m_y_ammucity_01`
end

local function clerkHurtNearby(store)
    local handle, ped = FindFirstPed()
    local success = true
    local hurt = false
    while success do
        if DoesEntityExist(ped) and not IsPedAPlayer(ped) then
            local model = GetEntityModel(ped)
            if (model == `mp_m_shopkeep_01` or model == `s_m_y_ammucity_01`) and #(GetEntityCoords(ped) - store) <= (Config.StoreRadiusMetres or 30.0) then
                if IsPedDeadOrDying(ped, true) or HasEntityBeenDamagedByAnyPed(ped) then
                    hurt = true
                    ClearEntityLastDamageEntity(ped)
                    break
                end
            end
        end
        success, ped = FindNextPed(handle)
    end
    EndFindPed(handle)
    return hurt
end

local function copSeesPlayer(playerPed, playerCoords)
    local handle, ped = FindFirstPed()
    local success = true
    local seen = false
    while success do
        if DoesEntityExist(ped) and not IsPedAPlayer(ped) and not IsPedDeadOrDying(ped, true) then
            local pedType = GetPedType(ped)
            if pedType == 6 or pedType == 27 then
                if #(playerCoords - GetEntityCoords(ped)) <= 150.0 and HasEntityClearLosToEntity(ped, playerPed, 17) then
                    seen = true
                    break
                end
            end
        end
        success, ped = FindNextPed(handle)
    end
    EndFindPed(handle)
    return seen
end

local function startRobbery(store)
    robbery = {
        store = store,
        endsAt = GetGameTimer() + ((Config.PoliceResponseSeconds or 120) * 1000),
        violent = false,
        released = false,
    }
    LocalPlayer.state:set('pvpStoreRobberyHold', true, false)
    notify('Ladenueberfall: Polizei ist unterwegs.', 'inform')
end

local function dispatchPoliceToStore(store)
    local handle, vehicle = FindFirstVehicle()
    local success = true
    while success do
        if DoesEntityExist(vehicle) and GetVehicleClass(vehicle) == 18 then
            local driver = GetPedInVehicleSeat(vehicle, -1)
            if driver ~= 0 and not IsPedAPlayer(driver) then
                SetVehicleSiren(vehicle, true)
                TaskVehicleDriveToCoord(driver, vehicle, store.x, store.y, store.z, 28.0, 0, GetEntityModel(vehicle), 786603, 8.0, true)
            end
        end
        success, vehicle = FindNextVehicle(handle)
    end
    EndFindVehicle(handle)
end

local function releasePolice(store, immediate)
    local playerId = PlayerId()
    SetPlayerWantedLevel(playerId, Config.RobberyWantedStars or 2, false)
    SetPlayerWantedLevelNow(playerId, false)
    SetPlayerWantedCentrePosition(playerId, store.x, store.y, store.z, false, false)
    LocalPlayer.state:set('pvpStoreRobberyHold', false, false)
    LocalPlayer.state:set('pvpWantedSearchAnchor', { x = store.x, y = store.y, z = store.z }, false)
    if not immediate then
        SetFakeWantedLevel(Config.RobberyWantedStars or 2)
    end
    if immediate then
        notify('Die Polizei hat dich im Laden gesehen.', 'error')
    else
        notify('Die Polizei ist am Laden angekommen.', 'error')
    end
    dispatchPoliceToStore(store)
    robbery.released = true
end

CreateThread(function()
    while true do
        local ped = PlayerPedId()
        local coords = GetEntityCoords(ped)
        local store = nearestStore(coords)
        local now = GetGameTimer()

        if store and not robbery and (now - lastRobberyEndedAt) > 20000 then
            if aimingAtClerk(ped) or clerkHurtNearby(store) or IsPedShooting(ped) then
                startRobbery(store)
            end
        end

        if robbery and not robbery.released then
            local violent = clerkHurtNearby(robbery.store) or IsPedShooting(ped)
            if violent and not robbery.violent then
                robbery.violent = true
                robbery.endsAt = math.min(robbery.endsAt, now + ((Config.SilentAlarmSeconds or 60) * 1000))
                notify('Stiller Alarm: die Polizei kommt schneller.', 'error')
            end

            -- Hold stars until the timer ends, unless a cop already sees the player.
            if GetPlayerWantedLevel(PlayerId()) > 0 and not copSeesPlayer(ped, coords) then
                ClearPlayerWantedLevel(PlayerId())
            end

            if copSeesPlayer(ped, coords) then
                releasePolice(robbery.store, true)
            elseif now >= robbery.endsAt then
                releasePolice(robbery.store, false)
            elseif Config.ShowPoliceTimer then
                local remain = math.max(0, math.ceil((robbery.endsAt - now) / 1000))
                SetTextFont(4)
                SetTextScale(0.45, 0.45)
                SetTextColour(robbery.violent and 220 or 255, robbery.violent and 40 or 255, 40, 220)
                SetTextOutline()
                BeginTextCommandDisplayText('STRING')
                AddTextComponentSubstringPlayerName(('POLIZEI IN %ss'):format(remain))
                EndTextCommandDisplayText(0.42, 0.88)
            end
            Wait(0)
        elseif robbery and robbery.released then
            if GetPlayerWantedLevel(PlayerId()) <= 0 then
                robbery = nil
                lastRobberyEndedAt = now
                LocalPlayer.state:set('pvpStoreRobberyHold', false, false)
            end
            Wait(250)
        else
            Wait(200)
        end
    end
end)
