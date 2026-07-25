import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;

import java.util.Locale;

public final class TB321FUDolbyCodecProbe {
    private TB321FUDolbyCodecProbe() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 1) {
            System.err.println("usage: TB321FUDolbyCodecProbe <codecName>");
            System.exit(2);
        }

        int dolbyCodecCount = 0;
        for (MediaCodecInfo info : new MediaCodecList(MediaCodecList.ALL_CODECS).getCodecInfos()) {
            String name = info.getName();
            StringBuilder types = new StringBuilder();
            boolean matches = name.toLowerCase(Locale.ROOT).contains("dolby");
            for (String type : info.getSupportedTypes()) {
                if (types.length() != 0) {
                    types.append(',');
                }
                types.append(type);
                matches |= type.toLowerCase(Locale.ROOT).contains("dolby");
            }
            if (matches) {
                dolbyCodecCount++;
                System.out.println("listed_codec=" + name
                        + " encoder=" + info.isEncoder()
                        + " types=" + types);
            }
        }
        System.out.println("listed_dolby_codec_count=" + dolbyCodecCount);

        String requestedCodec = args[0];
        MediaCodec codec = null;
        try {
            System.out.println("requested_codec=" + requestedCodec);
            codec = MediaCodec.createByCodecName(requestedCodec);
            System.out.println("actual_codec=" + codec.getName());
            System.out.println("create_succeeded=true");
        } finally {
            if (codec != null) {
                codec.release();
                System.out.println("release_succeeded=true");
            }
        }
    }
}
