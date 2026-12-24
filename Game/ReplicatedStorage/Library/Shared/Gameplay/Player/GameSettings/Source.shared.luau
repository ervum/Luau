return {
        ['Audiovisual'] = {
                ['ForceDay'] = false,
                ['ForceNight'] = false,
                ['ForceRain'] = false,

                ['FPSBoost'] = false,

                ['Music'] = true,
                ['SFX'] = true,
                ['GFX'] = true,
                ['VFX'] = true,
                
                ['Language'] = 'English',
        },
        
        ['Interactive'] = {
                ['Events'] = true,
                ['Trade'] = true,
                ['PvP'] = true,
        },
} :: {
        [string]: {
                [string]: (boolean | string),
        }
};