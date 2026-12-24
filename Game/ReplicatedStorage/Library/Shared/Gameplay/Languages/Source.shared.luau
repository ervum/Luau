return {
        ['English'] = {
                ['DataModification Attempt'] = 'You oughtn\'t to try modifying your data! Bad things could happen to you in the future (´･ω･` ?)',
                ['MultiSummoning Maximum Exceeded'] = 'Bitting off more than you can chew I see; you oughtn\'t to try summoning more than you\'re allowed to! Bad things could happen to you in the future (ノ > ω<。)ノ))☆.。' ,
                
                ['SoftShutdown'] = {
                        ['Title'] = 'Game is updating!',
                        ['Message'] = 'You will automatically be teleported back soon ヾ(•ω• `)o',
                },
        },
} :: { 
        [string]: {
                [string]: (string | { 
                        ['Title']: string,
                        ['Message']: string
                })           
        }
};