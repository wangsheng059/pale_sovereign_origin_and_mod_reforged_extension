// Four-times logical coordinates, selecting only existing pixels of each rider-free master.
// The near neck, chest and saddle lip cover the rider's lower edge. Back and saddle go underneath.
module.exports = {
  1: {height:123, cuts:[
    ["front","M0 337L97 333Q176 361 235 332L263 244 308 100 340 0H556V492H0Z"],
    ["saddle","M98 331L112 264 139 256 205 272 267 220 266 343 191 354Z"],
    ["back","*"]
  ]},
  3: {height:163, cuts:[
    ["front","M0 324Q57 351 101 325L125 328Q183 382 252 337L282 324 308 243 356 165 394 80H600V652H0Z"],
    ["saddle","M94 331L123 226H324L296 326 255 368 155 377Z"],
    ["back","*"]
  ]},
  4: {height:169, cuts:[
    ["front","M0 257Q72 269 141 310L181 374Q225 428 334 382L364 313 395 245 375 141 373 0H592V676H0Z"],
    ["saddle","M157 302H347L351 392 242 418 177 399Z"],
    ["back","*"]
  ]}
};
