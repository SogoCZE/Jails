#import "Bucket_Array";
#import "Basic";

Person :: struct {
    name: string;
    age: int;
}

for_expansion_test :: () {
    items: Bucket_Array(Person, 20);

    for item: items {
        log("Person %# name is %", it_index, item.name);
    }

    for *item: items {
        log("Person %# name is %", it_index, item.name);
    }

    for items {
        log("Person %# is % years old", it_index, it.age);
    }

    first := items[0];
    log("First is %", first.name);
}

Pair :: struct {
    first, second: int;
}

// Visits the first and then the second value.
for_expansion :: (pair: *Pair, body: Code, flags: For_Flags) #expand {
    `it := pair.first;
    `it_index := 0;
    #insert body;

    it = pair.second;
    it_index = 1;
    #insert body;
}

backwards :: (pair: *Pair, body: Code, flags: For_Flags) #expand {
    `it := pair.second;
    `it_index := 0;
    #insert body;

    it = pair.first;
    it_index = 1;
    #insert body;
}

custom_expansion_test :: () {
    pair := Pair.{1, 2};
    numbers: [..] int;

    for pair {
        log("pair value %", it);
    }

    for :backwards pair {
        log("backwards value %", it);
    }

    for numbers {
        log("number %", it);
    }
}
