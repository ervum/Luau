---> Durations go in seconds.
export type BoostsType = {
        [string]: {
                ['Consumed']: {
                        [number]: number        
                },
                
                ['Until']: number,
                ['Stacked']: number,
                ['Amount']: number,
        },
};



return {
	['Luck'] = {
		['Consumed'] = { },

		['Until'] = 0,
		['Stacked'] = 0,
		['Amount'] = 0,
	},
	
        ['Speed'] = {
                ['Consumed'] = { },
                
                ['Until'] = 0,
                ['Stacked'] = 0,
                ['Amount'] = 0,
        },
	
        ['Strength'] = {
                ['Consumed'] = { },

                ['Until'] = 0,
                ['Stacked'] = 0,
                ['Amount'] = 0,
	},
	
	['Dexterity'] = {
		['Consumed'] = { },

		['Until'] = 0,
		['Stacked'] = 0,
		['Amount'] = 0,
	},
} :: BoostsType;