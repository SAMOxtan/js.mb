const nums = [1, 2, 3, 4];
const doubled = nums.map(x => x * 2);
console.log('doubled:', doubled.join(','));
console.log('sum:', nums.reduce((a, b) => a + b, 0));
