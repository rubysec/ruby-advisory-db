Anylines="no"
for i in $(find $(git status |egrep "gems|rubies") -type f) ; do
    GHSANAME=$(grep "^ghsa: " $i |sed -e "s,ghsa: ,GHSA-," -e "s,$,.yml,")
    if [ -f $(dirname $i)/${GHSANAME} ] ; then
        echo "rm -f $(dirname $i)/$(basename $i) # Dup of $(dirname $i)/${GHSANAME}"
        Anylines="yes"
    fi
done
if [ "X${Anylines}X" == "XyesX" ] ; then
    echo "# Add the previous line(s) to lib/rad-ignores.sh file."
fi
