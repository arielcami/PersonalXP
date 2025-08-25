local MAX = 40
local MIN = 1
local sql = "SELECT rate, is_active FROM xp_rate WHERE player = "

-- Normalizar la base de datos al cargar el script
AuthDBExecute([[CREATE TABLE IF NOT EXISTS xp_rate (player INT UNSIGNED PRIMARY KEY, rate MEDIUMINT UNSIGNED, is_active TINYINT UNSIGNED DEFAULT 1)]])
AuthDBExecute("UPDATE xp_rate SET rate = " .. MAX .. " WHERE rate > " .. MAX)
AuthDBExecute("UPDATE xp_rate SET rate = " .. MIN .. " WHERE rate < " .. MIN)

local XP_GAIN

local function ON_PLAYER_LOGIN(e, P)
    local guid = P:GetGUIDLow()
    local xp = 1
    local isActive = 1
    local Q = AuthDBQuery(sql .. guid)

    if Q then
        xp = Q:GetUInt16(0)
        isActive = Q:GetUInt16(1)
    else
        AuthDBExecute("INSERT IGNORE INTO xp_rate (player, rate, is_active) VALUES (" .. guid .. ", 1, 1)")
    end

    -- Validar de nuevo en runtime para máxima seguridad
    if xp < MIN then xp = MIN end
    if xp > MAX then xp = MAX end

    local estado = (isActive == 1) and "Activada" or "Desactivada"
    P:SendBroadcastMessage('|CFFFF9900Tu ganancia de XP es de: ' .. xp .. 'x (' .. estado .. ')|r')
end

local function ON_PLAYER_GIVE_XP(e, P, AMOUNT, NPC, SOURCE)
    local guid = P:GetGUIDLow()
    local Q = AuthDBQuery(sql .. guid)
    local xp = Q:GetUInt16(0)
    local isActive = Q:GetUInt16(1)

    -- Validar en runtime para asegurar que no se pase de los nuevos límites
    if xp < MIN then xp = MIN end
    if xp > MAX then xp = MAX end

    XP_GAIN = (isActive == 1)
    local amount = 0

    if XP_GAIN then
        amount = xp * AMOUNT
        -- P:SendBroadcastMessage('|CFFFF9900XP ganada: ' .. amount .. ' - Fuente: ' .. SOURCE)
    end
    return amount
end

local function ON_PLAYER_CHAT(event, player, msg, Type, lang)
    local text = string.lower(msg)

    -- Comando: xp set <número>
    local prefix, value = string.match(text, "^(xp%s+set)%s+(.+)$")
    if prefix and value then
        local n = tonumber(value)

        if not n then
            player:SendBroadcastMessage('|CFFFF0000Error: Ingresa un número entero positivo.|r')
        else
            n = math.floor(n)
            if n < MIN then n = MIN end
            if n > MAX then n = MAX end
            local guid = player:GetGUIDLow()
            AuthDBExecute("UPDATE xp_rate SET rate = " .. n .. " WHERE player = " .. guid)
            player:SendBroadcastMessage('|CFFFF9900Tu nueva ganancia de XP es: ' .. n .. 'x|r')
        end
        return false
    end

    -- Comando: xp off
    if text == "xp off" then
        local guid = player:GetGUIDLow()
        AuthDBExecute("UPDATE xp_rate SET is_active = 0 WHERE player = " .. guid)
        player:SendBroadcastMessage('|CFFFF9900Has desactivado la ganancia de XP.|r')
        return false
    end

    -- Comando: xp on
    if text == "xp on" then
        local guid = player:GetGUIDLow()
        AuthDBExecute("UPDATE xp_rate SET is_active = 1 WHERE player = " .. guid)
        player:SendBroadcastMessage('|CFFFF9900Has activado la ganancia de XP.|r')
        return false
    end
end

RegisterPlayerEvent(12, ON_PLAYER_GIVE_XP)
RegisterPlayerEvent(3, ON_PLAYER_LOGIN)
RegisterPlayerEvent(18, ON_PLAYER_CHAT)
