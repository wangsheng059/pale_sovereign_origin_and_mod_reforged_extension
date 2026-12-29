// Four-times logical coordinates, selecting only existing pixels of each rider-free master.
// The near neck, chest and saddle lip cover the rider's lower edge. Back and saddle go underneath.
module.exports = {
  1: {height:123, cuts:[
    ["front","M0 337L97 333Q176 361 235 332L263 244 308 100 340 0H556V492H0Z"],
    ["saddle","M98 331L112 264 139 256 205 272 267 220 266 343 191 354Z"],
    ["back","*"]
  ]},
  3: {height:160, cuts:[
    ["front","M0 354L277 355 333 333 367 295 392 313Q406 366 532 351L559 341 588 253 678 76 785 0H875V118L857 352 939 420 975 640H0Z"],
    ["saddle","M367 303L376 227 560 226 590 268 551 350 450 366 386 341Z"],
    ["back","*"]
  ]},
  4: {height:155, cuts:[
    ["front","M0 0H348L342 182 362 226 397 259 424 291Q502 337 572 300L614 267 675 187 740 0H1072V620H0Z"],
    ["saddle","M378 248L398 191H637L621 277 584 310 498 336 412 296Z"],
    ["back","*"]
  ]}
};
