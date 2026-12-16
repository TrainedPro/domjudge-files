import java.io.*;
import java.util.*;

public class PrefixSums {
    public static void main(String[] args) throws IOException {
        BufferedReader in = new BufferedReader(new InputStreamReader(System.in));
        StringTokenizer st = new StringTokenizer(in.readLine());
        int n = Integer.parseInt(st.nextToken());
        int k = Integer.parseInt(st.nextToken());
        st = new StringTokenizer(in.readLine());
        long[] prefix = new long[n + 1];
        for (int i = 0; i < n; i++)
            prefix[i + 1] = prefix[i] + Long.parseLong(st.nextToken());
        long best = Long.MIN_VALUE;
        for (int i = 0; i + k <= n; i++)
            best = Math.max(best, prefix[i + k] - prefix[i]);
        System.out.println(best);
    }
}
