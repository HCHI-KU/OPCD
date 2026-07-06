GPUS_PER_NODE="${GPUS_PER_NODE:-4}"
MASTER_ADDR="${MASTER_ADDR:-127.0.0.1}"

echo ${MASTER_ADDR}
echo $OMPI_COMM_WORLD_RANK

ray stop --force

# if OMPI_COMM_WORLD_RANK is 0, then start the ray cluster, else print the value of MASTER_ADDR
if [ "${OMPI_COMM_WORLD_RANK:-0}" -eq 0 ]; then
    # Start Ray head node
    ray start --head --node-ip-address ${MASTER_ADDR} --num-gpus "${GPUS_PER_NODE}"
else
    echo ${MASTER_ADDR}
    ray start --address ${MASTER_ADDR}:6379  --num-gpus "${GPUS_PER_NODE}"
fi
