#include <stdio.h>
int myabs(int);
int mysum(int);
int myfact(int);
int myclamp(int, int, int);
int mygcd(int, int);

int main(void){
    printf("myabs(-5)=%d, myabs(7)=%d, myabs(0)=%d\n", myabs(-5), myabs(7), myabs(0));
    printf("mysum(5)=%d, mysum(0)=%d\n", mysum(5), mysum(0));
    printf("myfact(5)=%d, myfact(0)=%d\n", myfact(5), myfact(0));
    printf("myclamp(5, 0, 3)=%d, myclamp(-2, 0, 3)=%d, myclamp(2, 0, 3)=%d\n", myclamp(5, 0, 3), myclamp(-2, 0, 3), myclamp(2, 0, 3));
    printf("mygcd(48, 18)=%d, mygcd(7, 0)=%d\n", mygcd(48, 18), mygcd(7, 0));
    return 0;
}
